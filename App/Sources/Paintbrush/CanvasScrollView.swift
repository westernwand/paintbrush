// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// Scrolls and zooms the canvas, keeping it centred when it is smaller than the window.
final class CanvasScrollView: NSScrollView {
    static let zoomSteps: [CGFloat] = [
        0.05, 0.1, 0.25, 0.33, 0.5, 0.67, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32,
    ]

    /// Called when the zoom level changes.
    var onZoom: ((CGFloat) -> Void)?

    let sizeLabel = SelectionSizeLabel()
    let curveHandles: CurveHandlesView
    let transformBox: TransformBoxView

    init(canvas: CanvasView) {
        curveHandles = CurveHandlesView(canvas: canvas)
        transformBox = TransformBoxView(canvas: canvas)
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        contentView = CenteringClipView()
        documentView = canvas
        hasHorizontalScroller = true
        hasVerticalScroller = true
        autohidesScrollers = true
        backgroundColor = .underPageBackgroundColor
        allowsMagnification = true
        minMagnification = Self.zoomSteps.first!
        maxMagnification = Self.zoomSteps.last!
        NotificationCenter.default.addObserver(
            self, selector: #selector(pinchEnded), name: NSScrollView.didEndLiveMagnifyNotification,
            object: self)
        registerForDraggedTypes([.fileURL, .png, .tiff])
        addSubview(curveHandles)
        addSubview(transformBox)
        addSubview(sizeLabel)
        // Keeps them in place while scrolling and zooming.
        contentView.postsBoundsChangedNotifications = true
        contentView.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(visibleAreaChanged), name: name, object: contentView)
        }
    }

    @objc private func visibleAreaChanged(_ notification: Notification) {
        updateSizeLabel()
        updateGuides()
    }

    func updateGuides() {
        guard let canvas = documentView as? CanvasView else { return }
        curveHandles.frame = contentView.frame
        curveHandles.handles = canvas.tools.curveHandles?.map { curveHandles.convert($0, from: canvas) }
        transformBox.frame = contentView.frame
        transformBox.corners = canvas.tools.transformCorners?.map { transformBox.convert($0, from: canvas) }
    }

    func updateSizeLabel() {
        guard let canvas = documentView as? CanvasView, let area = canvas.tools.selection?.area,
            let outline = canvas.selectionBounds
        else {
            sizeLabel.isHidden = true
            return
        }
        sizeLabel.show(
            PixelSize(width: area.width, height: area.height), near: convert(outline, from: canvas),
            in: contentView.frame)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// Brings the canvas back into place after its size has changed.
    func canvasResized() {
        contentView.scroll(to: contentView.constrainBoundsRect(contentView.bounds).origin)
        reflectScrolledClipView(contentView)
        updateSizeLabel()
        updateGuides()
    }

    // MARK: Dropping images

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NSImage.canInit(with: sender.draggingPasteboard) || !Self.files(on: sender.draggingPasteboard).isEmpty
            ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let canvas = documentView as? CanvasView,
            let controller = window?.windowController as? DocumentWindowController
        else { return false }
        let point = canvas.convert(sender.draggingLocation, from: nil)
        let files = Self.files(on: sender.draggingPasteboard)
        if !files.isEmpty { return controller.addFiles(files, centeredAt: point) }
        guard let pixels = CanvasView.pixels(on: sender.draggingPasteboard) else { return false }
        controller.layers.add(pixels, centeredAt: point, as: "Add Layer")
        return true
    }

    static func files(on pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return urls as? [URL] ?? []
    }

    @objc private func pinchEnded(_ notification: Notification) { zoomChanged() }

    private func zoomChanged() {
        // The grid and checkerboard depend on the zoom level.
        documentView?.needsDisplay = true
        (documentView as? CanvasView)?.updateOverlay()
        onZoom?(magnification)
    }

    private var visibleCentre: NSPoint {
        let visible = contentView.documentVisibleRect
        return NSPoint(x: visible.midX, y: visible.midY)
    }

    /// Zooms around a canvas position, or the middle of the view.
    func setZoom(_ zoom: CGFloat, around point: NSPoint? = nil) {
        setMagnification(min(max(zoom, minMagnification), maxMagnification), centeredAt: point ?? visibleCentre)
        zoomChanged()
    }

    func stepZoom(zoomIn: Bool, around point: NSPoint? = nil) {
        // The margin skips a step that is practically the current level.
        let zoom = zoomIn
            ? Self.zoomSteps.first { $0 > magnification * 1.01 } ?? maxMagnification
            : Self.zoomSteps.last { $0 < magnification * 0.99 } ?? minMagnification
        setZoom(zoom, around: point)
    }

    @objc func zoomIn(_ sender: Any?) { stepZoom(zoomIn: true) }
    @objc func zoomOut(_ sender: Any?) { stepZoom(zoomIn: false) }

    @objc func zoomToActualSize(_ sender: Any?) { setZoom(1) }

    @objc func zoomToFit(_ sender: Any?) {
        guard let canvas = documentView?.frame.size, canvas.width > 0, canvas.height > 0 else { return }
        let space = contentSize
        setZoom(min(space.width / canvas.width, space.height / canvas.height))
    }
}

private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let canvas = documentView?.frame else { return bounds }
        if canvas.width < bounds.width { bounds.origin.x = canvas.midX - bounds.width / 2 }
        if canvas.height < bounds.height { bounds.origin.y = canvas.midY - bounds.height / 2 }
        return bounds
    }
}

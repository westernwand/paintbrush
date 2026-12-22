// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Scrolls and zooms the canvas, keeping it centred when it is smaller than the window.
final class CanvasScrollView: NSScrollView {
    static let zoomSteps: [CGFloat] = [
        0.05, 0.1, 0.25, 0.33, 0.5, 0.67, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32,
    ]

    /// Called when the zoom level changes.
    var onZoom: ((CGFloat) -> Void)?

    init(canvas: CanvasView) {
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
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    @objc private func pinchEnded(_ notification: Notification) { zoomChanged() }

    private func zoomChanged() {
        // The grid and checkerboard depend on the zoom level.
        documentView?.needsDisplay = true
        onZoom?(magnification)
    }

    private var visibleCentre: NSPoint {
        let visible = contentView.documentVisibleRect
        return NSPoint(x: visible.midX, y: visible.midY)
    }

    func setZoom(_ zoom: CGFloat) {
        setMagnification(min(max(zoom, minMagnification), maxMagnification), centeredAt: visibleCentre)
        zoomChanged()
    }

    @objc func zoomIn(_ sender: Any?) {
        // The margin skips a step that is practically the current level.
        setZoom(Self.zoomSteps.first { $0 > magnification * 1.01 } ?? maxMagnification)
    }

    @objc func zoomOut(_ sender: Any?) {
        setZoom(Self.zoomSteps.last { $0 < magnification * 0.99 } ?? minMagnification)
    }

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

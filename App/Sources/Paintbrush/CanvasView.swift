// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// Shows a document's image and draws on it with the mouse. One image pixel is one
/// point, and the scroll view around it does the zooming.
final class CanvasView: NSView {
    // This is a cycle, which the document breaks when it closes.
    private let document: ImageDocument
    private let settings: ToolSettings

    var showsGrid = UserDefaults.standard.bool(forKey: "ShowPixelGrid") {
        didSet {
            UserDefaults.standard.set(showsGrid, forKey: "ShowPixelGrid")
            needsDisplay = true
        }
    }

    /// The grid is only drawn when pixels are at least this many points wide.
    static let gridZoom: CGFloat = 6

    init(document: ImageDocument, settings: ToolSettings = .shared) {
        self.document = document
        self.settings = settings
        super.init(frame: NSRect(document.contents.bounds))
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Canvas")
        document.onChange = { [weak self] in self?.imageChanged(in: $0) }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var zoom: CGFloat { enclosingScrollView?.magnification ?? 1 }

    private func imageChanged(in area: PixelRect) {
        let size = document.contents.size
        if frame.size != NSSize(width: size.width, height: size.height) {
            setFrameSize(NSSize(width: size.width, height: size.height))
            needsDisplay = true
        } else {
            setNeedsDisplay(NSRect(area).insetBy(dx: -smoothingMargin, dy: -smoothingMargin))
        }
    }

    /// How far a pixel spreads when the image is shrunk to fit the screen.
    private var smoothingMargin: CGFloat { zoom < 1 ? (3 / zoom).rounded(.up) : 0 }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dirtyRect = dirtyRect.intersection(bounds)
        guard !dirtyRect.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        context.clip(to: dirtyRect)
        drawCheckerboard(in: dirtyRect, context)

        let area = PixelRect(covering: dirtyRect.insetBy(dx: -smoothingMargin, dy: -smoothingMargin))
            .intersection(document.flattened.bounds)
        if let image = document.flattened.makeImage(of: area) {
            context.saveGState()
            // Hard-edged pixels when zoomed in, and smooth ones when zoomed out.
            context.interpolationQuality = zoom >= 1 ? .none : .high
            context.translateBy(x: CGFloat(area.x), y: CGFloat(area.maxY))
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: area.width, height: area.height))
            context.restoreGState()
        }
        if showsGrid && zoom >= Self.gridZoom { drawGrid(in: dirtyRect, context) }
    }

    /// The background that shows through transparent pixels. Its squares stay the same
    /// size on screen at every zoom level.
    private func drawCheckerboard(in rect: NSRect, _ context: CGContext) {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(rect)
        let side = 8 / zoom
        var squares: [CGRect] = []
        for row in Int(rect.minY / side)...Int(rect.maxY / side) {
            for column in Int(rect.minX / side)...Int(rect.maxX / side) where (row + column) % 2 == 1 {
                squares.append(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
            }
        }
        context.setFillColor(gray: 0.85, alpha: 1)
        context.setShouldAntialias(false)
        context.fill(squares)
        context.setShouldAntialias(true)
    }

    private func drawGrid(in rect: NSRect, _ context: CGContext) {
        let line = 1 / (zoom * (window?.backingScaleFactor ?? 2))
        var lines: [CGRect] = []
        for x in Int(rect.minX)...Int(rect.maxX.rounded(.up)) {
            lines.append(CGRect(x: CGFloat(x), y: rect.minY, width: line, height: rect.height))
        }
        for y in Int(rect.minY)...Int(rect.maxY.rounded(.up)) {
            lines.append(CGRect(x: rect.minX, y: CGFloat(y), width: rect.width, height: line))
        }
        context.setFillColor(gray: 0.5, alpha: 0.6)
        context.fill(lines)
    }

    // MARK: Mouse

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: .crosshair)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let window, beginStroke(at: convert(event.locationInWindow, from: nil)) else {
            NSSound.beep()
            return
        }
        // Handle the whole drag here, so that no menu command can run in the middle.
        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking
        ) { event, stop in
            guard let event, event.type == .leftMouseDragged else {
                stop.pointee = true
                return
            }
            self.continueStroke(to: self.convert(event.locationInWindow, from: nil))
        }
        endStroke()
    }

    private var stroke: BrushStroke?

    /// Starts painting at a canvas position. Returns false if the active layer can't be
    /// drawn on.
    func beginStroke(at point: CGPoint) -> Bool {
        let layer = document.contents.activeLayer
        guard layer.isVisible, !layer.isLocked, layer.pixel(at: point) != nil else { return false }
        document.beginStep(settings.tool.name)
        stroke = BrushStroke(on: layer.bitmap, paint: settings.paint, width: settings.width)
        continueStroke(to: point)
        return true
    }

    func continueStroke(to point: CGPoint) {
        guard stroke != nil, let pixel = document.contents.activeLayer.pixel(at: point) else { return }
        document.draw { stroke!.move(to: pixel, on: &$0) }
    }

    func endStroke() {
        stroke = nil
        document.endStep()
    }
}

extension NSRect {
    init(_ rect: PixelRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

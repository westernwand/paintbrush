// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// Shows a document's image and draws on it with the mouse. One image pixel is one
/// point, and the scroll view around it does the zooming.
final class CanvasView: NSView, NSMenuItemValidation {
    // This is a cycle, which the document breaks when it closes.
    private let document: ImageDocument
    let tools: ToolController
    private let overlay: SelectionOverlay

    private let grid: GridSettings
    /// Called when the canvas has a new size.
    var onResize: (() -> Void)?

    init(document: ImageDocument, settings: ToolSettings = .shared, grid: GridSettings = .shared) {
        self.document = document
        self.grid = grid
        tools = ToolController(document: document, settings: settings)
        overlay = SelectionOverlay(frame: NSRect(document.contents.bounds))
        super.init(frame: NSRect(document.contents.bounds))
        addSubview(overlay)
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Canvas")
        document.onChange = { [weak self] in self?.imageChanged(in: $0) }
        document.willPerformCommand = { [weak self] in self?.tools.finishPending() }
        document.willUndoOrRedo = { [weak self] in self?.tools.cancelPending() }
        document.didUndoOrRedo = { [weak self] in self?.tools.deselect() }
        tools.onSelectionChange = { [weak self] in self?.updateOverlay() }
        tools.onPendingChange = { [weak self] in
            (self?.enclosingScrollView as? CanvasScrollView)?.updateGuides()
        }
        tools.zoomLevel = { [weak self] in self?.zoom ?? 1 }
        tools.mousePosition = { [weak self] in self?.mousePosition }
        tools.requestText = { [weak self] in
            guard let window = self?.window else { return }
            TextEntrySheet.show(on: window, color: settings.foreground, completion: $0)
        }
        tools.zoom = { [weak self] zoomIn, point in
            (self?.enclosingScrollView as? CanvasScrollView)?.stepZoom(zoomIn: zoomIn, around: point)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(toolWillChange), name: ToolSettings.toolWillChange, object: settings)
        NotificationCenter.default.addObserver(
            self, selector: #selector(gridChanged), name: GridSettings.didChange, object: grid)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    @objc private func gridChanged(_ notification: Notification) { needsDisplay = true }

    override func accessibilityValue() -> Any? {
        let size = document.contents.size
        let image = "\(size.width) by \(size.height) pixels"
        guard let area = tools.selection?.area else { return image }
        return image + ", \(area.width) by \(area.height) selected"
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var zoom: CGFloat { enclosingScrollView?.magnification ?? 1 }

    private func imageChanged(in area: PixelRect) {
        let size = document.contents.size
        if frame.size != NSSize(width: size.width, height: size.height) {
            setFrameSize(NSSize(width: size.width, height: size.height))
            needsDisplay = true
            updateOverlay()
            onResize?()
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
        if grid.isVisible(at: zoom) { drawGrid(in: dirtyRect, context) }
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
        let spacing = CGFloat(grid.spacing)
        for i in Int(rect.minX / spacing)...Int(rect.maxX / spacing) {
            lines.append(CGRect(x: CGFloat(i) * spacing, y: rect.minY, width: line, height: rect.height))
        }
        for i in Int(rect.minY / spacing)...Int(rect.maxY / spacing) {
            lines.append(CGRect(x: rect.minX, y: CGFloat(i) * spacing, width: rect.width, height: line))
        }
        context.setFillColor(grid.color.color.cgColor)
        context.fill(lines)
    }

    // MARK: Selection outline

    /// Call this when the selection or the zoom level changes.
    func updateOverlay() {
        overlay.frame = bounds
        overlay.show(selectionCorners, zoom: zoom)
        (enclosingScrollView as? CanvasScrollView)?.updateSizeLabel()
    }

    private var selectionCorners: [CGPoint]? {
        tools.selection.map { document.contents.activeLayer.canvasCorners(of: $0.area) }
    }

    /// The smallest rectangle on the canvas around the selection.
    var selectionBounds: NSRect? {
        guard let corners = selectionCorners else { return nil }
        let x = corners.map(\.x), y = corners.map(\.y)
        return NSRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    /// The selected part of the canvas, in whole pixels.
    var selectedCanvasArea: PixelRect? {
        guard let bounds = selectionBounds else { return nil }
        let area = PixelRect(covering: bounds).intersection(document.contents.bounds)
        return area.isEmpty ? nil : area
    }

    // MARK: Mouse

    /// The mouse's position on the canvas, if it is over the visible part.
    private var mousePosition: CGPoint? {
        guard let window else { return nil }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return visibleRect.contains(point) ? point : nil
    }

    private func position(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    @objc private func toolWillChange(_ notification: Notification) {
        tools.finishPending()
        tools.deselect()
        // The new tool has its own cursor. Ask again once it is in place.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window?.invalidateCursorRects(for: self)
        }
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: tools.settings.tool.cursor)
    }

    override func mouseMoved(with event: NSEvent) { tools.mouseMoved(to: position(of: event)) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        window.makeFirstResponder(self)
        guard tools.mouseDown(at: position(of: event), modifiers: event.modifierFlags) else {
            NSSound.beep()
            return
        }
        guard tools.isDragging else { return }
        // Handle the whole drag here, so that no menu command can run in the middle.
        var last = position(of: event)
        var nextTick = Date.now.addingTimeInterval(0.02)
        while true {
            let next = window.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp, .flagsChanged],
                until: tools.needsTicks ? nextTick : .distantFuture, inMode: .eventTracking, dequeue: true)
            if next?.type == .leftMouseUp { break }
            if let next {
                // Pressing Shift changes the shape even if the mouse stays still.
                if next.type == .leftMouseDragged { last = position(of: next) }
                tools.mouseDragged(to: last, modifiers: next.modifierFlags)
            }
            if tools.needsTicks && Date.now >= nextTick {
                tools.tick()
                nextTick = max(nextTick.addingTimeInterval(0.02), Date.now)
            }
        }
        tools.mouseUp()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // The commands go to whatever has the keyboard.
        window?.makeFirstResponder(self)
        return MainMenu.canvas()
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let settings = tools.settings
        // Option with the up or down arrow, as in the original.
        if event.modifierFlags.contains(.option), let arrow = event.specialKey,
            arrow == .upArrow || arrow == .downArrow {
            settings.width += arrow == .upArrow ? 1 : -1
            return
        }
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        guard isPlain, let key = event.charactersIgnoringModifiers?.lowercased().first else {
            return super.keyDown(with: event)
        }
        switch key {
        case "\u{1b}":
            if !tools.cancelPending() { tools.deselect() }
        case "\r", "\u{3}":  // Return and Enter
            if !tools.confirmPending() { super.keyDown(with: event) }
        case "\u{7f}", "\u{f728}":  // Delete and Forward Delete
            if !tools.deleteSelection() { NSSound.beep() }
        case "[": settings.width -= 1
        case "]": settings.width += 1
        case "x": settings.swapColors()
        default:
            guard let tool = Tool.allCases.first(where: { $0.key == key }) else {
                return super.keyDown(with: event)
            }
            settings.tool = tool
        }
    }

    // MARK: Menu commands

    /// Undo first abandons a curve or text that isn't finished.
    @objc func undo(_ sender: Any?) {
        if !tools.cancelPending() { document.undoManager?.undo() }
    }

    @objc func redo(_ sender: Any?) {
        tools.cancelPending()
        document.undoManager?.redo()
    }

    @objc func copy(_ sender: Any?) {
        if !copySelection(to: .general) { NSSound.beep() }
    }

    func copySelection(to pasteboard: NSPasteboard) -> Bool {
        guard let pixels = tools.selectedPixels else { return false }
        return Self.write(pixels, to: pasteboard)
    }

    private static func write(_ pixels: Bitmap, to pasteboard: NSPasteboard) -> Bool {
        guard let data = try? ImageFile.encode(pixels, as: .png) else { return false }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        // Some older apps only accept TIFF.
        if let tiff = try? ImageFile.encode(pixels, as: .tiff) { pasteboard.setData(tiff, forType: .tiff) }
        return true
    }

    @objc func cut(_ sender: Any?) {
        // Don't delete anything that couldn't be copied.
        guard copySelection(to: .general) else { return NSSound.beep() }
        if !tools.deleteSelection(named: "Cut") { NSSound.beep() }
    }

    @objc func delete(_ sender: Any?) {
        if !tools.deleteSelection() { NSSound.beep() }
    }

    @objc func paste(_ sender: Any?) {
        guard let pixels = Self.pixels(on: .general) else { return NSSound.beep() }
        let canvas = document.contents.size
        guard pixels.width > canvas.width || pixels.height > canvas.height, let window else {
            return place(pixels, growingCanvas: false)
        }
        let alert = NSAlert()
        alert.messageText = "The copied image is larger than the canvas"
        alert.informativeText = "It is \(pixels.width) × \(pixels.height) pixels, and the canvas is "
            + "\(canvas.width) × \(canvas.height). Paste as New Layer can shrink it to fit instead."
        alert.addButton(withTitle: "Enlarge Canvas")
        alert.addButton(withTitle: "Keep Canvas Size")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response != .alertThirdButtonReturn else { return }
            self?.place(pixels, growingCanvas: response == .alertFirstButtonReturn)
        }
    }

    private func place(_ pixels: Bitmap, growingCanvas: Bool) {
        // The top-left corner of what is visible, as in the original.
        let corner = visibleRect.intersection(bounds).origin
        if !tools.paste(pixels, at: corner, growingCanvas: growingCanvas) { NSSound.beep() }
    }

    @objc func copyMerged(_ sender: Any?) {
        if !copyMerged(to: .general) { NSSound.beep() }
    }

    /// Copies the image as it looks, with all layers, or the selected part of it.
    func copyMerged(to pasteboard: NSPasteboard) -> Bool {
        guard let pixels = document.flattened.cropped(to: selectedCanvasArea ?? document.contents.bounds) else {
            return false
        }
        return Self.write(pixels, to: pasteboard)
    }

    static func pixels(on pasteboard: NSPasteboard) -> Bitmap? {
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let pixels = try? ImageFile.decode(data) {
                return pixels
            }
        }
        // An image file copied in Finder, for example.
        guard let image = NSImage(pasteboard: pasteboard), let data = image.tiffRepresentation else { return nil }
        return try? ImageFile.decode(data)
    }

    override func selectAll(_ sender: Any?) { tools.selectAll() }

    @objc func deselect(_ sender: Any?) { tools.deselect() }

    @objc func clearImage(_ sender: Any?) {
        let layer = document.contents.activeLayer
        guard layer.isVisible, !layer.isLocked else { return NSSound.beep() }
        document.perform("Clear Image") { document in
            document.draw { bitmap in
                bitmap.fill(bitmap.bounds, with: .clear)
                return bitmap.bounds
            }
        }
        tools.deselect()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo):
            item.title = tools.hasPendingWork ? "Undo" : document.undoManager?.undoMenuItemTitle ?? "Undo"
            return tools.hasPendingWork || document.undoManager?.canUndo == true
        case #selector(redo):
            item.title = document.undoManager?.redoMenuItemTitle ?? "Redo"
            return document.undoManager?.canRedo == true
        case #selector(cut), #selector(copy(_:)), #selector(delete), #selector(deselect):
            return tools.selection != nil
        case #selector(paste):
            return NSImage.canInit(with: .general)
        default:
            return true
        }
    }
}

extension NSRect {
    init(_ rect: PixelRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

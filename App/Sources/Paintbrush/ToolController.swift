// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore

/// Turns mouse input on one canvas into changes to its document.
///
/// Positions arrive in canvas coordinates. The tools work in the active layer's own
/// pixels, so they also work on layers that have been moved, scaled or rotated.
final class ToolController {
    /// A preview that is redrawn from scratch on every mouse movement.
    private struct Preview {
        /// The layer without the preview.
        let base: Bitmap
        /// The part of the layer that the preview last covered.
        var area = PixelRect.empty
    }

    private struct Curve {
        var start: PixelPoint
        var end: PixelPoint
        var bends: [PixelPoint] = []
        var paint: Paint

        /// A single bend pulls on both ends, unless another one is still to come.
        func shape(isSingle: Bool) -> Shape {
            .curve(
                from: start, to: end, control1: bends.first ?? start,
                control2: bends.count == 1 && !isSingle ? end : bends.last ?? end)
        }
    }

    private enum CurvePoint {
        case start, end, bend(Int)
    }

    /// Pixels that Free Transform has lifted off the layer.
    private struct Transforming {
        var pixels: Bitmap
        /// Where they are on the canvas.
        var transform: LayerTransform
        /// To bring back if the transform is cancelled.
        var selection: Selection?
    }

    /// What the mouse is doing while its button is down.
    private enum Drag {
        case stroke
        case spray(Paint, PixelPoint)
        case shape(start: PixelPoint, stroke: Paint?, fill: Paint?)
        case curve(CurvePoint)
        case transform(TransformGrip, start: LayerTransform, from: CGPoint)
        case pickColor(forBackground: Bool)
        case select(from: PixelPoint)
        /// The offset is from the selection's corner to the mouse.
        case move(dx: Int, dy: Int)
    }

    /// Something that carries on between clicks, inside an open undo step.
    private enum Pending {
        case curve(Curve)
        case text(Bitmap)
        case transform(Transforming)
    }

    struct Selection {
        /// In the layer's own pixels.
        var area: PixelRect
        /// The pixels that have been picked up, once the selection has been moved or
        /// pasted. The document always shows them in place. Keeping them here means that
        /// moving again uncovers what is underneath.
        fileprivate var floating: Floating?
    }

    fileprivate struct Floating {
        var pixels: Bitmap
        /// The pixels to show, which may leave out the background colour.
        var shown: Bitmap
        /// The layer without those pixels.
        var base: Bitmap
    }

    private let document: ImageDocument
    let settings: ToolSettings
    private var drag: Drag?
    /// Kept outside `drag`, so that it can change without its pixels being copied.
    private var stroke: BrushStroke?
    private var pending: Pending? {
        didSet {
            let isTransforming = if case .transform = pending { true } else { false }
            if status.isTransforming != isTransforming { status.isTransforming = isTransforming }
            onPendingChange?()
        }
    }
    private var preview: Preview?

    private(set) var selection: Selection? {
        didSet { onSelectionChange?() }
    }

    var onSelectionChange: (() -> Void)?
    var onPendingChange: (() -> Void)?
    /// The canvas's zoom level, so that points are as easy to grab at every size.
    var zoomLevel: (() -> CGFloat)?
    let status = ToolStatus()
    /// Asks for text to place. The answer is nil if the user cancels.
    var requestText: ((@escaping (NSAttributedString?) -> Void) -> Void)?
    /// Zooms in or out around a canvas position.
    var zoom: ((_ zoomIn: Bool, _ point: CGPoint) -> Void)?
    /// The canvas position under the mouse, if it is over the canvas.
    var mousePosition: (() -> CGPoint?)?

    init(document: ImageDocument, settings: ToolSettings) {
        self.document = document
        self.settings = settings
    }

    // MARK: Mouse

    var isDragging: Bool { drag != nil }

    /// Whether `tick` should be called 50 times a second while the button is down.
    var needsTicks: Bool {
        if case .spray = drag { true } else { false }
    }

    /// Returns false if the tool can't be used here.
    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        // Holding Option swaps the two colours, as in the original.
        let isSwapped = modifiers.contains(.option)
        let primary = isSwapped ? settings.background : settings.foreground
        let secondary = isSwapped ? settings.foreground : settings.background

        if case .transform(let state) = pending {
            let grip = TransformGrip(
                at: point, on: state.transform, size: state.pixels.size, zoom: zoomLevel?() ?? 1)
            drag = .transform(grip, start: state.transform, from: point)
            return true
        }

        switch settings.tool {
        case .zoom:
            zoom?(!isSwapped, point)
            return true
        case .eyedropper:
            drag = .pickColor(forBackground: isSwapped)
            pickColor(at: point, forBackground: isSwapped)
            return true
        default:
            break
        }

        let layer = document.contents.activeLayer
        guard layer.isVisible, !layer.isLocked, let pixel = layer.pixel(at: point) else { return false }
        switch settings.tool {
        case .brush:
            startStroke(.color(primary), at: point)
        case .eraser:
            startStroke(.erase, at: point)
        case .airbrush:
            document.beginStep(settings.tool.name)
            drag = .spray(.color(primary), pixel)
            tick()
        case .fill:
            document.beginStep(settings.tool.name)
            document.draw { $0.floodFill(from: pixel, with: .color(primary), tolerance: settings.tolerance) }
            document.endStep()
        case .line:
            startShape(at: point, stroke: .color(primary), fill: nil)
        case .rectangle, .roundedRectangle, .ellipse:
            switch settings.fillStyle {
            case .outline: startShape(at: point, stroke: .color(primary), fill: nil)
            case .fill: startShape(at: point, stroke: nil, fill: .color(primary))
            case .both: startShape(at: point, stroke: .color(primary), fill: .color(secondary))
            }
        case .curve:
            if case .curve(var curve) = pending {
                if let grabbed = curvePoint(near: point) {
                    drag = .curve(grabbed)
                    return true
                }
                if curve.bends.count < settings.curveBends {
                    curve.bends.append(pixel)
                    pending = .curve(curve)
                    drag = .curve(.bend(curve.bends.count - 1))
                    mouseDragged(to: point, modifiers: modifiers)
                    return true
                }
                // The curve is complete, so this starts another one.
                finishPending()
            }
            document.beginStep(settings.tool.name)
            preview = Preview(base: document.contents.activeLayer.bitmap)
            pending = .curve(Curve(start: pixel, end: pixel, paint: .color(primary)))
            drag = .curve(.end)
            mouseDragged(to: point, modifiers: modifiers)
        case .text:
            if case .text = pending {
                moveText(to: point)
                pending = nil
                preview = nil
                document.endStep()
            } else {
                requestText? { [weak self] in self?.place($0) }
            }
        case .selection:
            if let selection, selection.area.contains(pixel) {
                pickUpSelection(copying: isSwapped)
                drag = .move(dx: pixel.x - selection.area.x, dy: pixel.y - selection.area.y)
            } else {
                selection = nil
                drag = .select(from: pixel)
            }
        case .zoom, .eyedropper:
            break
        }
        return true
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags = []) {
        guard let drag else { return }
        if case .pickColor(let forBackground) = drag {
            pickColor(at: point, forBackground: forBackground)
            return
        }
        let isSnapping = modifiers.contains(.shift)
        if case .transform(let grip, let start, let origin) = drag {
            guard case .transform(let state) = pending else { return }
            show(grip.dragged(start, size: state.pixels.size, from: origin, to: point, isSnapping: isSnapping))
            return
        }
        guard var pixel = document.contents.activeLayer.pixel(at: point) else { return }

        switch drag {
        case .stroke:
            document.draw { stroke?.move(to: pixel, on: &$0) ?? .empty }
        case .spray(let paint, _):
            self.drag = .spray(paint, pixel)
        case .shape(let start, let stroke, let fill):
            if isSnapping {
                pixel = settings.tool == .line
                    ? pixel.snappedToLine(from: start) : pixel.snappedToSquare(from: start)
            }
            let shape: Shape = switch settings.tool {
            case .rectangle: .rectangle(from: start, to: pixel)
            case .roundedRectangle: .roundedRectangle(from: start, to: pixel)
            case .ellipse: .ellipse(from: start, to: pixel)
            default: .line(from: start, to: pixel)
            }
            show { $0.draw(shape, stroke: stroke, fill: fill, width: self.settings.width) }
        case .curve(let moved):
            guard case .curve(var curve) = pending else { return }
            switch moved {
            case .start: curve.start = isSnapping ? pixel.snappedToLine(from: curve.end) : pixel
            case .end: curve.end = isSnapping ? pixel.snappedToLine(from: curve.start) : pixel
            case .bend(let i): curve.bends[i] = pixel
            }
            pending = .curve(curve)
            refreshPending()
        case .select(let start):
            let area = PixelRect(from: start, to: pixel)
                .intersection(document.contents.activeLayer.bitmap.bounds)
            // A click without a drag only removes the old selection.
            selection = area.isEmpty || start == pixel ? nil : Selection(area: area)
        case .move(let dx, let dy):
            moveSelection(to: PixelPoint(x: pixel.x - dx, y: pixel.y - dy))
        case .pickColor, .transform:
            break
        }
    }

    /// Continues an airbrush that is being held down.
    func tick() {
        guard case .spray(let paint, let pixel) = drag else { return }
        let airbrush = Airbrush(width: settings.width)
        document.draw { airbrush.spray(paint, at: pixel, on: &$0) }
    }

    func mouseUp() {
        defer { drag = nil }
        switch drag {
        case .stroke, .spray, .shape, .move:
            preview = nil
            stroke = nil
            document.endStep()
        case .curve:
            guard case .curve(let curve) = pending else { return }
            // A click without a drag.
            if curve.bends.isEmpty && curve.start == curve.end { cancelPending() }
        case .pickColor, .select, .transform, nil:
            break
        }
    }

    /// Follows the mouse while no button is down.
    func mouseMoved(to point: CGPoint) {
        if drag == nil { moveText(to: point) }
    }

    // MARK: Tools

    private func startStroke(_ paint: Paint, at point: CGPoint) {
        let bitmap = document.contents.activeLayer.bitmap
        document.beginStep(settings.tool.name)
        stroke = BrushStroke(on: bitmap, paint: paint, width: settings.width)
        drag = .stroke
        mouseDragged(to: point)
    }

    private func startShape(at point: CGPoint, stroke: Paint?, fill: Paint?) {
        let layer = document.contents.activeLayer
        guard let pixel = layer.pixel(at: point) else { return }
        document.beginStep(settings.tool.name)
        preview = Preview(base: layer.bitmap)
        drag = .shape(start: pixel, stroke: stroke, fill: fill)
        mouseDragged(to: point)
    }

    /// Replaces the last preview with a new one.
    private func show(_ body: (inout Bitmap) -> PixelRect) {
        guard var preview else { return }
        document.draw { bitmap in
            bitmap.copy(preview.area, from: preview.base)
            let old = preview.area
            preview.area = body(&bitmap)
            return old.union(preview.area)
        }
        self.preview = preview
    }

    private func pickColor(at point: CGPoint, forBackground: Bool) {
        guard abs(point.x) < 1e6, abs(point.y) < 1e6 else { return }
        let pixel = PixelPoint(x: Int(point.x.rounded(.down)), y: Int(point.y.rounded(.down)))
        guard let color = document.contents.color(at: pixel, from: settings.colorSource) else { return }
        if forBackground { settings.background = color } else { settings.foreground = color }
    }

    // MARK: Text

    private func place(_ text: NSAttributedString?) {
        // Another window may have changed the tool while the sheet was open.
        guard settings.tool == .text, pending == nil,
            let text, let pixels = text.renderedPixels()
        else { return }
        document.beginStep(Tool.text.name)
        preview = Preview(base: document.contents.activeLayer.bitmap)
        pending = .text(pixels)
        // Show it right away, without waiting for the mouse to move.
        if let point = mousePosition?() { moveText(to: point) }
    }

    private func moveText(to point: CGPoint) {
        guard case .text(let pixels) = pending,
            let corner = document.contents.activeLayer.pixel(at: point)
        else { return }
        show { $0.stamp(pixels, at: corner) }
    }

    // MARK: Curve

    /// The points of the unfinished curve, on the canvas.
    var curveHandles: CurveHandlesView.Handles? {
        guard case .curve(let curve) = pending else { return nil }
        let layer = document.contents.activeLayer
        func center(of pixel: PixelPoint) -> CGPoint {
            let corners = layer.canvasCorners(of: PixelRect(x: pixel.x, y: pixel.y, width: 1, height: 1))
            return CGPoint(x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2)
        }
        return CurveHandlesView.Handles(
            start: center(of: curve.start), end: center(of: curve.end), bends: curve.bends.map(center),
            hasSharedBend: curve.bends.count == 1 && settings.curveBends == 1)
    }

    /// The point of the unfinished curve that a click would grab.
    private func curvePoint(near point: CGPoint) -> CurvePoint? {
        guard let handles = curveHandles else { return nil }
        let reach = GuideView.reach / (zoomLevel?() ?? 1)
        var points = handles.bends.enumerated().map { (CurvePoint.bend($0.offset), $0.element) }
        points += [(.end, handles.end), (.start, handles.start)]
        return points
            .map { ($0.0, hypot($0.1.x - point.x, $0.1.y - point.y)) }
            .filter { $0.1 <= reach }
            .min { $0.1 < $1.1 }?.0
    }

    /// Redraws an unfinished curve or transform after its options have changed.
    func refreshPending() {
        switch pending {
        case .curve(let curve):
            show {
                $0.draw(
                    curve.shape(isSingle: self.settings.curveBends == 1), stroke: curve.paint,
                    width: self.settings.width)
            }
            onPendingChange?()
        case .transform(let state):
            show(state.transform)
        case .text, nil:
            break
        }
    }

    // MARK: Free Transform

    /// The corners of what is being transformed, on the canvas.
    var transformCorners: [CGPoint]? {
        guard case .transform(let state) = pending else { return nil }
        return state.transform.corners(of: state.pixels.size)
    }

    /// Starts transforming the selection, or everything on the active layer. Returns false
    /// if there is nothing to transform, or the layer can't be changed.
    @discardableResult
    func beginTransform(named name: String = "Free Transform") -> Bool {
        if case .transform = pending { return true }
        if pending != nil { finishPending() }
        let layer = document.contents.activeLayer
        guard layer.isVisible, !layer.isLocked else { return false }

        let bitmap = layer.bitmap
        let pixels: Bitmap
        var base: Bitmap
        let area: PixelRect
        if let selection {
            guard let selected = selection.floating.map({ withoutBackground($0.pixels) })
                ?? bitmap.cropped(to: selection.area).map(withoutBackground) else { return false }
            pixels = selected
            area = selection.area
            if let floating = selection.floating {
                base = floating.base
            } else {
                base = bitmap
                base.fill(area, with: .clear)
            }
        } else {
            guard let visible = bitmap.visibleBounds, let all = bitmap.cropped(to: visible) else { return false }
            pixels = all
            area = visible
            base = Bitmap(size: bitmap.size)
        }
        guard pixels.visibleBounds != nil else { return false }

        document.beginStep(name)
        preview = Preview(base: base, area: area)
        let origin = layer.origin
        let start = LayerTransform(x: Double(area.x + origin.x), y: Double(area.y + origin.y))
        let old = selection
        selection = nil
        pending = .transform(Transforming(pixels: pixels, transform: start, selection: old))
        show(start)
        return true
    }

    /// Adds an image as a new layer, scaled down to fit the canvas, and leaves it open for
    /// adjustments. Cancelling removes the layer again.
    func place(_ pixels: Bitmap, named name: String, as command: String) {
        finishPending()
        selection = nil
        let canvas = document.contents.size
        let empty = Bitmap(size: canvas)
        document.beginStep(command)
        document.addLayer(Layer(name: name, content: .raster(empty)))
        preview = Preview(base: empty)
        let scale = min(
            Double(canvas.width) / Double(pixels.width), Double(canvas.height) / Double(pixels.height), 1)
        let start = LayerTransform(
            x: Double(canvas.width - pixels.width) / 2, y: Double(canvas.height - pixels.height) / 2,
            scaleX: scale, scaleY: scale)
        pending = .transform(Transforming(pixels: pixels, transform: start))
        show(start)
    }

    func flipTransform(horizontally: Bool) {
        guard case .transform(let state) = pending else { return }
        var transform = state.transform
        // Flip what is on screen, whichever way it is turned.
        if horizontally { transform.scaleX *= -1 } else { transform.scaleY *= -1 }
        transform.rotation = -transform.rotation
        show(transform)
    }

    /// Turns a quarter clockwise.
    func turnTransform() {
        guard case .transform(let state) = pending else { return }
        var transform = state.transform
        transform.rotation += .pi / 2
        show(transform)
    }

    private func show(_ transform: LayerTransform) {
        guard case .transform(var state) = pending else { return }
        var transform = transform
        transform.resampling = settings.resampling
        state.transform = transform.aligned(for: state.pixels.size)
        pending = .transform(state)
        let origin = document.contents.activeLayer.origin
        show { $0.stamp(state.pixels, with: state.transform.moved(x: -Double(origin.x), y: -Double(origin.y))) }
    }

    /// Keeps the result, making the layer larger if part of it is outside.
    private func apply(_ state: Transforming) {
        let layer = document.contents.activeLayer
        let current = layer.canvasBounds
        let result = state.transform.box(of: state.pixels.size)
        var area = document.contents.bounds.union(result)
        if let preview, let rest = preview.base.visibleBounds {
            area = area.union(PixelRect(
                x: rest.x + current.x, y: rest.y + current.y, width: rest.width, height: rest.height))
        }
        if let preview, current.union(result) != current,
            PixelSize(width: area.width, height: area.height).isSupported {
            var pixels = Bitmap(width: area.width, height: area.height)
            pixels.stamp(preview.base, at: PixelPoint(x: current.x - area.x, y: current.y - area.y))
            pixels.stamp(state.pixels, with: state.transform.moved(x: -Double(area.x), y: -Double(area.y)))
            document.updateLayer(layer.id) {
                $0.content = .raster(pixels)
                $0.transform = LayerTransform(x: Double(area.x), y: Double(area.y))
            }
        }
        preview = nil
        document.endStep()
    }

    // MARK: Between clicks

    var hasPendingWork: Bool { pending != nil }

    /// Keeps an unfinished curve or transform as it is. Returns false if there is none.
    func confirmPending() -> Bool {
        switch pending {
        case .curve, .transform:
            finishPending()
            return true
        case .text, nil:
            return false
        }
    }

    /// Finishes whatever is still going on, before another tool or command takes over.
    /// A curve or transform is kept as it is. Text that hasn't been placed is dropped.
    func finishPending() {
        switch pending {
        case .curve:
            pending = nil
            preview = nil
            document.endStep()
        case .transform(let state):
            pending = nil
            apply(state)
        case .text:
            cancelPending()
        case nil:
            break
        }
        selection?.floating = nil
    }

    /// Abandons a curve, transform or text that isn't finished. Returns false if there was none.
    @discardableResult
    func cancelPending() -> Bool {
        guard let pending else { return false }
        self.pending = nil
        preview = nil
        document.cancelStep()
        if case .transform(let state) = pending { selection = state.selection }
        return true
    }

    // MARK: Selection

    func deselect() {
        selection = nil
    }

    func selectAll() {
        settings.tool = .selection
        finishPending()
        let layer = document.contents.activeLayer, canvas = document.contents.size
        let area = PixelRect(
            x: -layer.origin.x, y: -layer.origin.y, width: canvas.width, height: canvas.height)
            .intersection(layer.bitmap.bounds)
        selection = area.isEmpty ? nil : Selection(area: area)
    }

    /// Makes a layer active, and keeps the selection in the same place on the canvas.
    func activate(_ id: Layer.ID) {
        guard id != document.contents.activeLayerID else { return }
        finishPending()
        let old = document.contents.activeLayer.origin
        document.activate(id)
        guard var area = selection?.area else { return }
        let layer = document.contents.activeLayer
        area.x += old.x - layer.origin.x
        area.y += old.y - layer.origin.y
        area = area.intersection(layer.bitmap.bounds)
        selection = area.isEmpty ? nil : Selection(area: area)
    }

    /// Lifts the selected pixels, leaving a transparent hole, or a copy of them.
    private func pickUpSelection(copying: Bool) {
        guard var selection else { return }
        let bitmap = document.contents.activeLayer.bitmap
        guard let pixels = selection.floating?.pixels ?? bitmap.cropped(to: selection.area) else { return }
        var base = selection.floating?.base ?? bitmap
        if copying {
            base = bitmap
        } else if selection.floating == nil {
            base.fill(selection.area, with: .clear)
        }
        selection.floating = Floating(pixels: pixels, shown: withoutBackground(pixels), base: base)
        self.selection = selection
        document.beginStep("Move Selection")
        preview = Preview(base: selection.floating!.base, area: selection.area)
    }

    private func withoutBackground(_ pixels: Bitmap) -> Bitmap {
        settings.selectionOmitsBackground ? pixels.removing(settings.background) : pixels
    }

    private func moveSelection(to corner: PixelPoint) {
        guard var selection, let floating = selection.floating else { return }
        show { $0.stamp(floating.shown, at: corner) }
        (selection.area.x, selection.area.y) = (corner.x, corner.y)
        self.selection = selection
    }

    /// The selected pixels, for the clipboard.
    var selectedPixels: Bitmap? {
        guard let selection else { return nil }
        return selection.floating?.pixels ?? document.contents.activeLayer.bitmap.cropped(to: selection.area)
    }

    /// Erases the selected pixels. Returns false if there is no selection, or the layer
    /// can't be changed.
    @discardableResult
    func deleteSelection(named name: String = "Delete") -> Bool {
        let layer = document.contents.activeLayer
        guard let selection, layer.isVisible, !layer.isLocked else { return false }
        document.beginStep(name)
        document.draw { bitmap in
            if let base = selection.floating?.base {
                bitmap.copy(selection.area, from: base)
            } else {
                bitmap.fill(selection.area, with: .clear)
            }
            return selection.area
        }
        document.endStep()
        self.selection = nil
        return true
    }

    /// Adds pixels to the active layer as a selection that can be moved. The canvas can
    /// grow to fit them, as part of the same undo step.
    @discardableResult
    func paste(_ pixels: Bitmap, at point: CGPoint, growingCanvas: Bool = false) -> Bool {
        guard document.contents.activeLayer.isVisible, !document.contents.activeLayer.isLocked else {
            return false
        }
        settings.tool = .selection
        finishPending()
        document.beginStep("Paste")
        var point = point
        if growingCanvas {
            let old = document.contents.size
            let new = PixelSize(width: max(old.width, pixels.width), height: max(old.height, pixels.height))
            if new.isSupported { document.changeImage { $0.resizeCanvas(to: new) } }
            point = .zero
        }
        // All of that may have changed the layer, so look at it only now.
        let layer = document.contents.activeLayer
        guard let corner = layer.pixel(at: point) else {
            document.cancelStep()
            return false
        }
        selection = Selection(
            area: PixelRect(x: corner.x, y: corner.y, width: pixels.width, height: pixels.height),
            floating: Floating(pixels: pixels, shown: withoutBackground(pixels), base: layer.bitmap))
        preview = Preview(base: layer.bitmap)
        moveSelection(to: corner)
        preview = nil
        document.endStep()
        return true
    }
}

/// What the palette needs to know about a canvas's tools.
@Observable
final class ToolStatus {
    fileprivate(set) var isTransforming = false
}

extension Layer {
    /// The canvas position of the layer's top-left pixel. The app's layers never have any
    /// other transform, because `ImageDocument` turns it into pixels.
    var origin: PixelPoint { PixelPoint(x: canvasBounds.x, y: canvasBounds.y) }
}

extension NSAttributedString {
    /// The text as pixels, trimmed to the letters with a clear pixel on each side.
    /// Nil if there is nothing to see.
    func renderedPixels() -> Bitmap? {
        guard length > 0 else { return nil }
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let unlimited = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let lines = boundingRect(with: unlimited, options: options, context: nil).integral

        // Letters can reach far outside their lines, and further than the measured
        // bounds. Leave plenty of room around them, and trim it afterwards.
        var largest: CGFloat = 12
        enumerateAttribute(.font, in: NSRange(location: 0, length: length)) { font, _, _ in
            if let font = font as? NSFont { largest = max(largest, font.boundingRectForFont.height) }
        }
        let area = lines.insetBy(dx: -largest, dy: -largest).integral
        let size = PixelSize(width: Int(min(area.width, 1e6)), height: Int(min(area.height, 1e6)))
        guard size.isSupported else { return nil }

        var bitmap = Bitmap(size: size)
        bitmap.draw { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            draw(
                with: NSRect(x: -area.minX, y: -area.minY, width: lines.width, height: lines.height),
                options: options, context: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let ink = bitmap.visibleBounds else { return nil }
        return bitmap.cropped(to: PixelRect(x: ink.x - 1, y: ink.y - 1, width: ink.width + 2, height: ink.height + 2))
    }
}

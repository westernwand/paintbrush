// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
@testable import Paintbrush

private let blue = Pixel(red: 0, green: 0, blue: 255)

private struct Setup {
    let controller: DocumentWindowController
    let document: ImageDocument
    let settings: ToolSettings
    var layers: LayersModel { controller.layers }
    var tools: ToolController { controller.canvas.tools }
    var undo: UndoManager { document.undoManager! }
    var names: [String] { layers.rows.map(\.name) }

    init(_ tool: Tool = .brush, contents: PaintDocument = PaintDocument(size: small)) {
        document = makeDocument(contents)
        settings = makeSettings(tool)
        controller = DocumentWindowController(document: document, settings: settings)
    }

    func drag(_ points: (Double, Double)..., modifiers: NSEvent.ModifierFlags = []) {
        let points = points.map { CGPoint(x: $0.0, y: $0.1) }
        guard tools.mouseDown(at: points[0], modifiers: modifiers) else { return }
        for point in points.dropFirst() { tools.mouseDragged(to: point, modifiers: modifiers) }
        tools.mouseUp()
    }

    func area(of color: Pixel) -> PixelRect {
        var area = PixelRect.empty
        let image = document.flattened
        for y in 0..<image.height {
            for x in 0..<image.width where image[x, y] == color {
                area = area.union(PixelRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return area
    }
}

@Suite(.serialized)
struct LayerTests {
    @Test func thePanelOpensWithTheSecondLayer() {
        let setup = Setup()
        #expect(!setup.controller.showsLayersPanel)
        setup.layers.add()
        #expect(setup.controller.showsLayersPanel && setup.names == ["Layer 1", "Background"])
        setup.controller.toggleLayersPanel(nil)
        setup.layers.add()
        #expect(!setup.controller.showsLayersPanel, "stays closed once the user has closed it")

        var layered = PaintDocument(size: small)
        layered.add(Layer(name: "A", content: .raster(Bitmap(size: small))))
        #expect(Setup(contents: layered).controller.showsLayersPanel)
    }

    @Test func everyCommandCanBeUndone() throws {
        let setup = Setup()
        let layers = setup.layers, original = setup.document.contents.layers
        layers.add()
        setup.drag((3, 3), (9, 3))
        layers.rename(layers.activeID, to: "  Lines ")
        layers.duplicate()
        #expect(setup.names == ["Lines copy", "Lines", "Background"])
        layers.setBlendMode(.multiply)
        layers.beginOpacityChange()
        for value in [0.9, 0.7, 0.5] { layers.setOpacity(value) }
        layers.endOpacityChange()
        #expect(layers.activeRow?.opacity == 0.5 && setup.undo.undoActionName == "Layer Opacity")
        layers.moveRows(from: [0], to: 3)
        #expect(setup.names == ["Lines", "Background", "Lines copy"])
        layers.move(by: 1)
        #expect(setup.names == ["Lines", "Lines copy", "Background"])
        layers.toggleVisibility(of: layers.activeID)
        layers.toggleVisibility(of: layers.activeID)
        layers.toggleLock(of: layers.activeID)
        #expect(!layers.canDelete && !layers.canMergeDown)
        layers.toggleLock(of: layers.activeID)
        layers.mergeDown()
        #expect(setup.names == ["Lines", "Background"])
        layers.mergeVisible()
        layers.add()
        layers.flatten()
        layers.add()
        layers.delete()
        #expect(setup.names == ["Background"] && !layers.canDelete)

        let last = setup.document.contents.layers, image = setup.document.flattened
        var count = 0
        while setup.undo.canUndo { setup.undo.undo(); count += 1 }
        #expect(count == 18 && setup.document.contents.layers == original)
        #expect(setup.document.flattened == Compositor.flatten(setup.document.contents))
        while setup.undo.canRedo { setup.undo.redo() }
        #expect(setup.document.contents.layers == last && setup.document.flattened == image)
    }

    @Test func toolsDrawOnTheActiveLayer() {
        let setup = Setup()
        let background = setup.layers.activeID
        setup.layers.add()
        setup.drag((3, 3), (9, 3))
        #expect(setup.document.contents.layers[0].bitmap[5, 3] == .white)
        #expect(setup.document.contents.layers[1].bitmap[5, 3] == red)
        setup.layers.activate(background)
        #expect(!setup.document.isDocumentEdited || setup.undo.undoActionName == "Brush")
        setup.layers.toggleLock(of: background)
        #expect(!setup.tools.mouseDown(at: CGPoint(x: 5, y: 5)), "locked")
    }

    @Test func filesAndPastedImagesBecomeLayers() throws {
        let setup = Setup()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageFile.encode(Bitmap(width: 30, height: 10, fill: red), as: .png).write(to: url)
        #expect(setup.controller.addFiles([url], centeredAt: CGPoint(x: 20, y: 15)))
        #expect(setup.area(of: red) == PixelRect(x: 5, y: 10, width: 30, height: 10))
        #expect(!setup.tools.hasPendingWork, "it fits, so there is nothing to ask")
        #expect(setup.names[0] == url.deletingPathExtension().lastPathComponent)

        // Tools can draw anywhere on it, not only on the image's own pixels.
        setup.settings.foreground = blue
        setup.drag((3.5, 3.5), (9.5, 3.5))
        #expect(setup.area(of: blue) == PixelRect(x: 3, y: 3, width: 7, height: 1))
    }

    @Test func theClipboardBecomesALayer() throws {
        let setup = Setup()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(!setup.controller.addLayer(from: pasteboard), "nothing copied")
        pasteboard.clearContents()
        pasteboard.setData(try ImageFile.encode(Bitmap(width: 6, height: 4, fill: red), as: .png), forType: .png)
        #expect(setup.controller.addLayer(from: pasteboard))
        #expect(setup.names == ["Layer 1", "Background"])
        #expect(setup.area(of: red).width == 6 && setup.area(of: red).height == 4)
        setup.undo.undo()
        #expect(setup.names == ["Background"])
    }

    @Test func largeImagesAreFittedAndCanBeResized() {
        let setup = Setup()
        let large = Bitmap(width: 400, height: 200, fill: red)
        func add() { setup.layers.add(large, named: "Photo", centeredAt: .zero, as: "Paste as New Layer") }
        let fitted = PixelRect(x: 0, y: 5, width: 40, height: 20)
        add()
        #expect(setup.area(of: red) == fitted && setup.tools.status.isTransforming)
        #expect(setup.names == ["Photo", "Background"] && setup.controller.showsLayersPanel)

        #expect(setup.tools.cancelPending())
        #expect(setup.names == ["Background"] && setup.area(of: red).isEmpty && !setup.undo.canUndo)

        add()
        setup.controller.scrollView.setZoom(8)
        setup.drag((40, 25), (20, 15), modifiers: .shift)
        #expect(setup.area(of: red) == PixelRect(x: 0, y: 5, width: 20, height: 10))
        #expect(setup.tools.confirmPending() && setup.undo.undoActionName == "Paste as New Layer")
        setup.undo.undo()
        #expect(setup.names == ["Background"] && !setup.undo.canUndo, "one step for all of it")
        setup.undo.redo()
        #expect(setup.area(of: red) == PixelRect(x: 0, y: 5, width: 20, height: 10))

        // Adding several keeps each of them.
        add()
        add()
        setup.layers.add()
        #expect(setup.names == ["Layer 4", "Photo", "Photo", "Photo", "Background"])
        #expect(setup.area(of: red) == fitted)
    }

    @Test func theSelectionStaysInPlaceOnAnotherLayer() {
        var contents = PaintDocument(size: small)
        let background = contents.activeLayerID
        contents.add(Layer(
            name: "Large", content: .raster(Bitmap(width: 100, height: 60, fill: red)),
            transform: LayerTransform(x: -30, y: -15)))
        let setup = Setup(.selection, contents: contents)
        setup.tools.selectAll()
        #expect(setup.controller.canvas.selectionBounds == NSRect(x: 0, y: 0, width: 40, height: 30))
        setup.drag((5, 5), (5, 5))
        setup.tools.deselect()
        setup.drag((5.5, 5.5), (14.5, 9.5))
        let before = setup.controller.canvas.selectionBounds
        setup.layers.activate(background)
        #expect(before == NSRect(x: 5, y: 5, width: 10, height: 5) && setup.controller.canvas.selectionBounds == before)
    }

    @Test func thumbnailsFollowTheLayers() {
        let setup = Setup()
        setup.layers.add()
        setup.layers.updateThumbnails()
        let old = setup.layers.thumbnails[setup.layers.activeID]
        #expect(old != nil && setup.layers.thumbnails.count == 2)
        setup.drag((3, 3), (9, 3))
        setup.layers.updateThumbnails()
        #expect(setup.layers.thumbnails[setup.layers.activeID] !== old)
        setup.layers.delete()
        setup.layers.updateThumbnails()
        #expect(setup.layers.thumbnails.count == 1)
    }

    // MARK: Free Transform

    /// A red rectangle from (10, 10), 10 wide and 5 high, on a layer of its own.
    private func setupWithRectangle() -> Setup {
        var contents = PaintDocument(size: small)
        var pixels = Bitmap(size: small)
        pixels.fill(PixelRect(x: 10, y: 10, width: 10, height: 5), with: red)
        contents.add(Layer(name: "Shape", content: .raster(pixels)))
        let setup = Setup(contents: contents)
        // So that the handles don't cover the whole rectangle.
        setup.controller.scrollView.setZoom(8)
        return setup
    }

    @Test func movingScalingAndTurning() {
        let setup = setupWithRectangle()
        #expect(setup.tools.beginTransform() && setup.tools.status.isTransforming)
        setup.drag((15, 12), (20.2, 15.1))
        #expect(setup.area(of: red) == PixelRect(x: 15, y: 13, width: 10, height: 5))
        setup.drag((25, 18), (35, 20))
        #expect(setup.area(of: red) == PixelRect(x: 15, y: 13, width: 20, height: 7), "the bottom-right corner")
        setup.drag((15, 16.5), (25, 16.5))
        #expect(setup.area(of: red) == PixelRect(x: 25, y: 13, width: 10, height: 7), "the left side")
        setup.tools.turnTransform()
        #expect(setup.area(of: red).width == 7 && setup.area(of: red).height == 10)
        #expect(!setup.undo.canUndo)
        #expect(setup.tools.confirmPending() && !setup.tools.status.isTransforming)
        #expect(setup.undo.undoActionName == "Free Transform")
        setup.undo.undo()
        #expect(setup.area(of: red) == PixelRect(x: 10, y: 10, width: 10, height: 5))
    }

    @Test func shiftKeepsProportionsAndSnapsTurns() {
        let setup = setupWithRectangle()
        setup.tools.beginTransform()
        setup.drag((20, 15), (30, 16), modifiers: .shift)
        #expect(setup.area(of: red) == PixelRect(x: 10, y: 10, width: 20, height: 10))
        // From the right of the box to below it, a bit less than a quarter turn.
        setup.drag((36, 15), (21, 29), modifiers: .shift)
        #expect(setup.area(of: red) == PixelRect(x: 15, y: 5, width: 10, height: 20))
    }

    @Test func draggingPastTheOtherSideFlips() {
        var contents = PaintDocument(size: small, background: .clear)
        contents.draw {
            $0.fill(PixelRect(x: 10, y: 10, width: 5, height: 8), with: red)
            $0.fill(PixelRect(x: 15, y: 10, width: 5, height: 8), with: blue)
            return $0.bounds
        }
        let setup = Setup(contents: contents)
        setup.controller.scrollView.setZoom(8)
        setup.tools.beginTransform()
        setup.drag((20, 14), (0, 14))
        #expect(setup.area(of: red) == PixelRect(x: 5, y: 10, width: 5, height: 8))
        #expect(setup.area(of: blue) == PixelRect(x: 0, y: 10, width: 5, height: 8))
        setup.tools.flipTransform(horizontally: true)
        #expect(setup.area(of: red).x == 0 && setup.area(of: blue).x == 5)
    }

    @Test func partsOutsideTheCanvasAreKept() {
        let setup = setupWithRectangle()
        setup.tools.beginTransform()
        setup.drag((15, 12), (0, 12))
        #expect(setup.area(of: red) == PixelRect(x: 0, y: 10, width: 5, height: 5))
        #expect(setup.tools.confirmPending())
        #expect(setup.area(of: red) == PixelRect(x: 0, y: 10, width: 5, height: 5))
        setup.tools.beginTransform()
        setup.drag((2, 12), (22, 12))
        setup.settings.tool = .line
        #expect(setup.area(of: red) == PixelRect(x: 15, y: 10, width: 10, height: 5), "choosing a tool applies it")
        #expect(setup.document.contents.activeLayer.bitmap.visibleBounds?.width == 10)
    }

    @Test func transformingASelectionAndCancelling() {
        var contents = PaintDocument(size: small)
        contents.draw { $0.fill(PixelRect(x: 10, y: 10, width: 10, height: 8), with: red); return $0.bounds }
        let setup = Setup(.selection, contents: contents)
        setup.controller.scrollView.setZoom(8)
        let before = setup.document.flattened
        setup.drag((10.5, 10.5), (14.5, 17.5))
        #expect(setup.tools.beginTransform() && setup.tools.selection == nil)
        setup.drag((12, 14), (32, 14))
        #expect(setup.area(of: .clear) == PixelRect(x: 10, y: 10, width: 5, height: 8))
        #expect(setup.area(of: red) == PixelRect(x: 15, y: 10, width: 20, height: 8))
        #expect(setup.tools.cancelPending())
        #expect(setup.document.flattened == before && !setup.undo.canUndo)
        #expect(setup.tools.selection?.area == PixelRect(x: 10, y: 10, width: 5, height: 8), "comes back")
    }

    @Test func thereMustBeSomethingToTransform() {
        let setup = Setup()
        setup.layers.add()
        #expect(!setup.tools.beginTransform(), "an empty layer")
        setup.layers.activate(setup.document.contents.layers[0].id)
        #expect(setup.tools.beginTransform() && setup.tools.confirmPending())
        setup.layers.toggleLock(of: setup.layers.activeID)
        #expect(!setup.tools.beginTransform(), "a locked layer")
        #expect(setup.undo.undoActionName == "Lock Layer", "an unchanged transform isn't a step")
    }

    @Test func smoothTransformsLookTheSameOnceApplied() {
        for resampling in Resampling.allCases {
            let setup = setupWithRectangle()
            setup.settings.resampling = resampling
            setup.tools.beginTransform()
            setup.drag((20, 15), (38, 24))
            setup.drag((9, 5), (4, 12))
            let preview = setup.document.flattened
            #expect(setup.tools.confirmPending())
            #expect(setup.document.flattened == preview, "\(resampling)")
        }
    }

    @Test func clicksOutsideTheImageReachTheCanvas() {
        let setup = setupWithRectangle()
        let scrollView = setup.controller.scrollView
        scrollView.setZoom(1)
        let corner = scrollView.convert(NSPoint(x: 5, y: 5), to: scrollView.superview)
        #expect(scrollView.hitTest(corner) !== setup.controller.canvas)
        setup.tools.beginTransform()
        #expect(scrollView.hitTest(corner) === setup.controller.canvas)
    }
}

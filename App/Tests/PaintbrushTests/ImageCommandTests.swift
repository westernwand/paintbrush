// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
@testable import Paintbrush

private struct Setup {
    let controller: DocumentWindowController
    let document: ImageDocument
    var tools: ToolController { controller.canvas.tools }
    var size: PixelSize { document.contents.size }
    var undo: UndoManager { document.undoManager! }

    init(_ tool: Tool = .selection, contents: PaintDocument? = nil) {
        // Red on the left, so that turning shows.
        var image = PaintDocument(size: small)
        image.draw { $0.fill(PixelRect(x: 0, y: 0, width: 10, height: 30), with: red); return $0.bounds }
        document = makeDocument(contents ?? image)
        controller = DocumentWindowController(document: document, settings: makeSettings(tool))
    }

    func select(_ x: Double, _ y: Double, _ toX: Double, _ toY: Double) {
        _ = tools.mouseDown(at: CGPoint(x: x + 0.5, y: y + 0.5))
        tools.mouseDragged(to: CGPoint(x: toX + 0.5, y: toY + 0.5))
        tools.mouseUp()
    }
}

@Suite(.serialized)
struct ImageCommandTests {
    @Test func turningUpdatesTheWindow() {
        let setup = Setup()
        setup.controller.rotateImageRight(nil)
        #expect(setup.size == PixelSize(width: 30, height: 40))
        #expect(setup.controller.canvas.frame.size == NSSize(width: 30, height: 40))
        #expect(setup.controller.window!.subtitle.hasPrefix("30 × 40"))
        #expect(setup.document.flattened[5, 0] == red && setup.document.flattened[5, 39] == .white)
        setup.controller.flipImageVertical(nil)
        #expect(setup.document.flattened[5, 39] == red)
        setup.undo.undo()
        setup.undo.undo()
        #expect(setup.controller.window!.subtitle.hasPrefix("40 × 30") && setup.document.flattened[0, 5] == red)
        #expect(setup.controller.canvas.frame.size == NSSize(width: 40, height: 30))
    }

    @Test func croppingToTheSelection() {
        let setup = Setup()
        setup.select(8, 5, 15, 9)
        setup.controller.cropToSelection(nil)
        #expect(setup.size == PixelSize(width: 8, height: 5) && setup.tools.selection == nil)
        #expect(setup.document.flattened[1, 0] == red && setup.document.flattened[2, 0] == .white)
        // Tools still work on the smaller canvas.
        setup.tools.settings.tool = .brush
        setup.select(7, 4, 7, 4)
        #expect(setup.document.flattened[7, 4] == red)
    }

    @Test func turningOnlyTheLayerOrSelection() {
        let setup = Setup()
        setup.controller.layers.add(Bitmap(width: 10, height: 4, fill: red), centeredAt: CGPoint(x: 20, y: 15), as: "Paste")
        setup.controller.rotateLayer(nil)
        #expect(setup.size == small && setup.undo.undoActionName == "Rotate Layer")
        #expect(setup.document.contents.activeLayer.bitmap.visibleBounds == PixelRect(x: 18, y: 10, width: 4, height: 10))
        #expect(!setup.tools.hasPendingWork)

        let other = Setup()
        other.select(5, 0, 14, 29)
        other.controller.flipLayerHorizontal(nil)
        #expect(other.document.flattened[4, 3] == red && other.document.flattened[5, 3] == .white)
        #expect(other.document.flattened[14, 3] == red && other.document.flattened[15, 3] == .white)
    }

    @Test func invertingTheSelectionOrLayer() {
        let setup = Setup()
        setup.select(5, 5, 14, 9)
        setup.controller.invertColors(nil)
        #expect(setup.document.flattened[5, 5] == Pixel(red: 0, green: 255, blue: 255))
        #expect(setup.document.flattened[14, 9] == .black && setup.document.flattened[15, 9] == .white)
        setup.undo.undo()
        setup.tools.deselect()
        setup.controller.invertColors(nil)
        #expect(setup.document.flattened[39, 29] == .black)
    }

    @Test func copyingAllLayers() {
        let setup = Setup()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        setup.controller.layers.add()
        #expect(setup.controller.canvas.copyMerged(to: pasteboard))
        #expect(CanvasView.pixels(on: pasteboard) == setup.document.flattened)
        setup.select(8, 5, 15, 9)
        #expect(setup.controller.canvas.copyMerged(to: pasteboard))
        #expect(CanvasView.pixels(on: pasteboard)?.size == PixelSize(width: 8, height: 5))
        #expect(CanvasView.pixels(on: pasteboard)?[0, 0] == red)
    }

    @Test func pastingCanEnlargeTheCanvas() {
        let setup = Setup()
        let large = Bitmap(width: 60, height: 20, fill: red)
        #expect(setup.tools.paste(large, at: CGPoint(x: 7, y: 7), growingCanvas: true))
        #expect(setup.size == PixelSize(width: 60, height: 30))
        #expect(setup.document.flattened[59, 19] == red && setup.document.flattened[59, 20] == .clear)
        #expect(setup.tools.selection?.area == PixelRect(x: 0, y: 0, width: 60, height: 20))
        setup.undo.undo()
        #expect(setup.size == small && !setup.undo.canUndo, "one step")
    }

    @Test func theSizeDialogKeepsProportions() {
        let model = ResizeDialog.Model(kind: .image, original: PixelSize(width: 400, height: 300))
        #expect(!model.canApply)
        model.width = 200
        #expect(model.size == PixelSize(width: 200, height: 150) && model.canApply)
        model.unit = .percent
        #expect(model.width == 50 && model.height == 50)
        model.height = 25
        #expect(model.size == PixelSize(width: 100, height: 75))
        model.keepsProportions = false
        model.width = 100
        #expect(model.size == PixelSize(width: 400, height: 75))
        model.width = 1e30
        #expect(!model.size.isSupported)
        model.width = -5
        #expect(model.size.width == 1)
    }

    @Test func theCanvasSizeDialogPlacesTheImage() {
        let model = ResizeDialog.Model(kind: .canvas, original: small)
        model.width = 50
        model.height = 21
        #expect(model.offset == PixelPoint(x: 5, y: -5), "centered")
        model.anchor = (2, 0)
        #expect(model.offset == PixelPoint(x: 10, y: 0))
        model.newSpace = .background
        var contents = PaintDocument(size: small)
        model.apply(to: &contents, background: red)
        #expect(contents.size == PixelSize(width: 50, height: 21))
        #expect(contents.layers[0].bitmap[9, 0] == red && contents.layers[0].bitmap[10, 0] == .white)
    }
}

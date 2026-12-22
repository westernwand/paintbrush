// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
@testable import Paintbrush

private let blue = Pixel(red: 0, green: 0, blue: 255)
private let white = Bitmap(width: 40, height: 30, fill: .white)

private struct Setup {
    let document: ImageDocument
    let settings: ToolSettings
    let canvas: CanvasView
    var tools: ToolController { canvas.tools }
    var image: Bitmap { document.flattened }
    var undo: UndoManager { document.undoManager! }

    init(_ tool: Tool, contents: PaintDocument = PaintDocument(size: small)) {
        document = makeDocument(contents)
        settings = makeSettings(tool)
        settings.background = blue
        canvas = CanvasView(document: document, settings: settings)
    }

    /// Presses at the first point, moves through the rest, and lets go.
    @discardableResult
    func drag(_ points: (Double, Double)..., modifiers: NSEvent.ModifierFlags = []) -> Bool {
        let points = points.map { CGPoint(x: $0.0 + 0.5, y: $0.1 + 0.5) }
        guard tools.mouseDown(at: points[0], modifiers: modifiers) else { return false }
        for point in points.dropFirst() { tools.mouseDragged(to: point, modifiers: modifiers) }
        tools.mouseUp()
        return true
    }

    func count(_ color: Pixel) -> Int {
        var count = 0
        for y in 0..<image.height { for x in 0..<image.width where image[x, y] == color { count += 1 } }
        return count
    }
}

@Suite(.serialized)
struct ToolTests {
    @Test(arguments: [Tool.line, .rectangle, .roundedRectangle, .ellipse])
    func shapePreviewsLeaveNoTrace(tool: Tool) {
        let setup = Setup(tool)
        setup.drag((2, 2), (35, 28), (30, 3), (20, 20))
        let wandering = setup.image
        let direct = Setup(tool)
        direct.drag((2, 2), (20, 20))
        #expect(wandering == direct.image)
        #expect(setup.undo.undoActionName == tool.name)
        setup.undo.undo()
        #expect(setup.image == white)
    }

    @Test func fillStylesAndSwappedColors() {
        let setup = Setup(.rectangle)
        setup.settings.fillStyle = .both
        setup.drag((2, 2), (12, 12))
        #expect(setup.image[2, 7] == red && setup.image[7, 7] == blue)
        setup.drag((20, 2), (30, 12), modifiers: .option)
        #expect(setup.image[20, 7] == blue && setup.image[25, 7] == red)
        setup.settings.fillStyle = .fill
        setup.drag((2, 15), (12, 25))
        #expect(setup.image[2, 20] == red && setup.image[7, 20] == red)
    }

    @Test func shiftMakesSquares() {
        let setup = Setup(.rectangle)
        setup.drag((2, 2), (30, 12), modifiers: .shift)
        #expect(setup.image[12, 12] == red && setup.image[13, 2] == .white)
    }

    @Test func curvesTakeThreeDrags() {
        let setup = Setup(.curve)
        setup.drag((2, 15), (35, 15))
        #expect(setup.count(red) == 34, "a straight line at first")
        #expect(setup.tools.hasPendingWork && !setup.undo.canUndo)
        setup.drag((10, 2))
        #expect(setup.tools.hasPendingWork)
        setup.drag((25, 28))
        #expect(setup.tools.hasPendingWork, "still adjustable")
        #expect(setup.tools.confirmPending() && !setup.tools.hasPendingWork)
        #expect(setup.image[2, 15] == red && setup.image[35, 15] == red)
        #expect((0..<13).contains { setup.image[12, $0] == red }, "bends up")
        #expect((17..<30).contains { setup.image[26, $0] == red }, "and then down")
        setup.undo.undo()
        #expect(setup.image == white && !setup.undo.canUndo)
    }

    @Test func curvesWithOneBendTakeTwoDrags() {
        let setup = Setup(.curve)
        setup.settings.curveBends = 1
        setup.drag((2, 25), (36, 25))
        #expect(setup.tools.hasPendingWork)
        setup.drag((10, 10), (19, 5))
        #expect(setup.tools.confirmPending() && setup.undo.undoActionName == "Curve")
        for x in 2...36 {
            for y in 0..<30 where setup.image[x, y] == red {
                let mirrored = (y - 1...y + 1).contains { (0..<30).contains($0) && setup.image[38 - x, $0] == red }
                #expect(mirrored, "the bend is even")
            }
        }
        #expect((0..<13).contains { setup.image[19, $0] == red })
    }

    @Test func curvesShowTheirPoints() {
        let setup = Setup(.curve)
        let scrollView = CanvasScrollView(canvas: setup.canvas)
        let tools = setup.tools
        #expect(tools.curveHandles == nil && scrollView.curveHandles.isHidden)
        setup.drag((2, 15), (35, 15))
        #expect(tools.curveHandles == .init(start: CGPoint(x: 2.5, y: 15.5), end: CGPoint(x: 35.5, y: 15.5)))
        #expect(!scrollView.curveHandles.isHidden)
        setup.drag((10, -20))
        #expect(tools.curveHandles?.bends == [CGPoint(x: 10.5, y: -19.5)], "also outside the image")
        #expect(tools.mouseDown(at: CGPoint(x: 25.5, y: 28.5)))
        #expect(tools.curveHandles?.bends.count == 2)
        tools.mouseUp()
        #expect(tools.confirmPending())
        #expect(tools.curveHandles == nil && scrollView.curveHandles.isHidden)

        setup.drag((2, 15), (35, 15))
        tools.cancelPending()
        #expect(scrollView.curveHandles.isHidden)
    }

    @Test func curvePointsCanBeAdjusted() {
        let setup = Setup(.curve)
        setup.drag((2, 15), (35, 15))
        setup.drag((36, 16), (35, 25))
        #expect(setup.tools.curveHandles?.end == CGPoint(x: 35.5, y: 25.5) && setup.tools.curveHandles?.bends == [])
        setup.drag((12, 2))
        setup.drag((24, 5))
        setup.drag((3, 14), (4, 28))
        setup.drag((12, 2), (12, 12))
        setup.drag((24, 5), (24, 12))
        setup.drag((24, 12))
        let adjusted = setup.tools.curveHandles
        #expect(adjusted?.start == CGPoint(x: 4.5, y: 28.5))
        #expect(adjusted?.bends == [CGPoint(x: 12.5, y: 12.5), CGPoint(x: 24.5, y: 12.5)])

        // The same as drawing it that way at once.
        let direct = Setup(.curve)
        direct.drag((4, 28), (35, 25))
        direct.drag((12, 12))
        direct.drag((24, 12))
        #expect(setup.image == direct.image)

        // Dragging elsewhere keeps this curve and starts another.
        setup.drag((20, 1), (38, 1))
        #expect(setup.undo.undoActionName == "Curve" && setup.tools.curveHandles?.bends == [])
        setup.tools.cancelPending()
        #expect(setup.image == direct.image)
        setup.undo.undo()
        #expect(setup.image == white)
    }

    @Test func curveOptionsApplyWhileAdjusting() {
        let setup = Setup(.curve)
        setup.drag((2, 15), (35, 15))
        let thin = setup.count(red)
        setup.settings.width = 5
        setup.tools.refreshPending()
        #expect(setup.count(red) > thin * 4)
        setup.settings.width = 1
        setup.tools.refreshPending()
        #expect(setup.count(red) == thin)
    }

    @Test func pastingKeepsAnOpenCurve() {
        let setup = Setup(.curve)
        setup.drag((2, 25), (35, 25))
        setup.tools.paste(Bitmap(width: 2, height: 2, fill: blue), at: .zero)
        #expect(setup.count(red) == 34 && setup.count(blue) == 4)
    }

    @Test func unfinishedCurves() throws {
        let setup = Setup(.curve)
        setup.drag((2, 15), (35, 15))
        #expect(try ProjectFile().read(setup.document.fileWrapper(ofType: "")).activeLayer.bitmap == white,
            "autosave leaves it out")
        setup.canvas.undo(nil)
        #expect(setup.image == white && !setup.tools.hasPendingWork)

        setup.drag((2, 15), (35, 15))
        setup.settings.tool = .brush
        #expect(setup.count(red) == 34 && setup.undo.canUndo, "choosing another tool keeps it")

        setup.settings.tool = .curve
        setup.drag((10, 10))
        #expect(!setup.tools.hasPendingWork, "a click without a drag does nothing")
    }

    @Test func undoingPastAnUnfinishedCurveStaysInStep() {
        let setup = Setup(.line)
        setup.drag((0, 0), (5, 0))
        setup.settings.tool = .curve
        setup.drag((2, 15), (35, 15))
        // As when the window handles Undo, and not the canvas.
        setup.undo.undo()
        #expect(setup.image == white)
        setup.undo.redo()
        #expect(setup.image[3, 0] == red && setup.count(red) == 6)
    }

    @Test func fillingWithATolerance() {
        let setup = Setup(.fill)
        setup.document.perform("Dot") {
            $0.draw { $0[5, 5] = Pixel(red: 250, green: 250, blue: 250); return $0.bounds }
        }
        setup.drag((0, 0))
        #expect(setup.image[5, 5] != red && setup.count(red) == 1199)
        setup.undo.undo()
        setup.settings.tolerance = 10
        setup.drag((0, 0))
        #expect(setup.count(red) == 1200)
    }

    @Test func pickingColors() {
        var contents = PaintDocument(size: small)
        contents.add(Layer(name: "Empty", content: .raster(Bitmap(size: small))))
        let setup = Setup(.eyedropper, contents: contents)
        setup.drag((3, 3))
        #expect(setup.settings.foreground == .white)
        setup.settings.colorSource = .activeLayer
        setup.drag((3, 3), modifiers: .option)
        #expect(setup.settings.background == .clear)
        #expect(!setup.undo.canUndo)
    }

    @Test func theAirbrushKeepsSprayingWhileHeld() {
        let setup = Setup(.airbrush)
        setup.settings.width = 4
        #expect(setup.tools.mouseDown(at: CGPoint(x: 20, y: 15)) && setup.tools.needsTicks)
        let first = setup.count(red)
        for _ in 0..<20 { setup.tools.tick() }
        #expect(first > 0 && setup.count(red) > first * 3)
        setup.tools.mouseUp()
        #expect(!setup.tools.needsTicks)
        setup.undo.undo()
        #expect(setup.image == white)
    }

    // MARK: Text

    private let text = NSAttributedString(
        string: "Hi\nfj", attributes: [.font: NSFont(name: "Helvetica", size: 10)!, .foregroundColor: NSColor.black])

    @Test func textFollowsTheMouseAndIsPlacedByAClick() {
        let setup = Setup(.text)
        setup.tools.requestText = { $0(self.text) }
        setup.tools.mousePosition = { CGPoint(x: 3, y: 2) }
        setup.drag((3, 2))
        #expect(setup.image != white, "shown before the mouse moves")
        #expect(setup.tools.hasPendingWork && !setup.undo.canUndo)

        setup.tools.mouseMoved(to: CGPoint(x: 38, y: 28))
        setup.tools.mouseMoved(to: CGPoint(x: 10, y: 2))
        setup.drag((10, 2))
        #expect(!setup.tools.hasPendingWork && setup.undo.undoActionName == "Text")
        #expect((0..<30).allSatisfy { setup.image[5, $0] == .white }, "no trace of the previews")
        setup.undo.undo()
        #expect(setup.image == white)
    }

    @Test func theFormatMenuWorksOnTheTextBox() throws {
        let format = try #require(MainMenu.make().items.compactMap(\.submenu).first { $0.title == "Format" })
        let items = format.items.flatMap { $0.submenu?.items ?? [$0] }.filter { !$0.isSeparatorItem }
        #expect(items.count == 24)
        let textView = NSTextView()
        for item in items {
            let action = try #require(item.action)
            #expect(item.target?.responds(to: action) ?? (textView.responds(to: action) || NSApplication.shared.responds(to: action)),
                "\(item.title)")
        }
        textView.isRichText = true
        textView.textStorage?.setAttributedString(text)
        textView.selectAll(nil)
        textView.loosenKerning(nil)
        textView.underline(nil)
        let changed = textView.attributedString()
        #expect(changed.attribute(.kern, at: 0, effectiveRange: nil) != nil)
        #expect(changed.renderedPixels() != text.renderedPixels(), "the styles are drawn")
    }

    @Test func textCanBeCancelled() {
        let setup = Setup(.text)
        setup.tools.requestText = { $0(nil) }
        setup.drag((3, 2))
        #expect(!setup.tools.hasPendingWork)
        setup.tools.requestText = { $0(self.text) }
        setup.tools.mousePosition = { CGPoint(x: 3, y: 2) }
        setup.drag((3, 2))
        setup.settings.tool = .brush
        #expect(setup.image == white && !setup.undo.canUndo, "choosing another tool drops it")
    }

    @Test func textFitsInItsPixels() throws {
        for font in ["Helvetica", "Zapfino", "Times New Roman Italic"].compactMap({ NSFont(name: $0, size: 40) }) {
            let pixels = try #require(
                NSAttributedString(string: "fjÅg\nQy", attributes: [.font: font]).renderedPixels())
            var inked = 0, edge = 0
            for y in 0..<pixels.height {
                for x in 0..<pixels.width where pixels[x, y].a > 0 {
                    inked += 1
                    if x == 0 || y == 0 || x == pixels.width - 1 || y == pixels.height - 1 { edge += 1 }
                }
            }
            #expect(inked > 200 && edge == 0, "\(font.fontName) is cut off")
        }
        #expect(NSAttributedString().renderedPixels() == nil)
    }

    @Test func textIsDroppedIfTheToolChangedMeanwhile() {
        let setup = Setup(.text)
        var answer: ((NSAttributedString?) -> Void)?
        setup.tools.requestText = { answer = $0 }
        setup.drag((3, 2))
        setup.settings.tool = .brush
        answer?(text)
        #expect(!setup.tools.hasPendingWork)
        setup.drag((3, 2))
        #expect(setup.undo.undoActionName == "Brush")
    }

    // MARK: Selection

    /// White, with a red square from (5, 5) to (9, 9).
    private func setupWithSquare() -> Setup {
        var contents = PaintDocument(size: small)
        contents.draw { $0.draw(
            .rectangle(from: PixelPoint(x: 5, y: 5), to: PixelPoint(x: 9, y: 9)), fill: .color(red)) }
        return Setup(.selection, contents: contents)
    }

    @Test func theSelectionShowsItsSize() {
        let document = makeDocument(PaintDocument(size: small))
        let controller = DocumentWindowController(document: document, settings: makeSettings(.selection))
        let tools = controller.canvas.tools, scrollView = controller.scrollView
        let label = scrollView.sizeLabel
        #expect(label.isHidden)
        #expect(tools.mouseDown(at: CGPoint(x: 5.5, y: 5.5)))
        tools.mouseDragged(to: CGPoint(x: 16.5, y: 9.5))
        #expect(!label.isHidden && label.text == "12 × 5", "while dragging")
        tools.mouseDragged(to: CGPoint(x: 90, y: 90))
        #expect(label.text == "35 × 25", "stops at the edge of the image")
        tools.mouseUp()

        for zoom in CanvasScrollView.zoomSteps {
            scrollView.setZoom(zoom)
            #expect(label.isHidden || scrollView.contentView.frame.contains(label.frame), "at \(zoom)")
        }
        tools.deselect()
        #expect(label.isHidden)
    }

    @Test func movingASelection() {
        let setup = setupWithSquare()
        let before = setup.image
        setup.drag((9, 9), (5, 5))
        #expect(setup.tools.selection?.area == PixelRect(x: 5, y: 5, width: 5, height: 5))
        #expect(setup.image == before && !setup.undo.canUndo, "selecting changes nothing")

        setup.drag((6, 6), (39, 0), (16, 6))
        #expect(setup.image[5, 5] == .clear && setup.image[15, 5] == red && setup.image[19, 9] == red)
        #expect(setup.count(red) == 25 && setup.count(.clear) == 25)
        // Moving on uncovers what was there.
        setup.drag((16, 6), (26, 16))
        #expect(setup.image[15, 5] == .white && setup.image[25, 15] == red)
        #expect(setup.count(red) == 25 && setup.count(.clear) == 25)

        setup.undo.undo()
        #expect(setup.image[15, 5] == red && setup.tools.selection == nil)
        setup.undo.undo()
        #expect(setup.image == before)
    }

    @Test func movingOffTheEdgeAndBackLosesNothing() {
        let setup = setupWithSquare()
        setup.drag((5, 5), (9, 9))
        setup.drag((6, 6), (-1, 6))
        #expect(setup.count(red) == 15)
        setup.tools.selection.map { #expect($0.area.x == -2) }
        setup.drag((0, 6), (10, 6))
        #expect(setup.count(red) == 25)
    }

    @Test func optionDraggingCopies() {
        let setup = setupWithSquare()
        setup.drag((5, 5), (9, 9))
        setup.drag((6, 6), (16, 6), modifiers: .option)
        setup.drag((16, 6), (26, 6), modifiers: .option)
        #expect(setup.count(red) == 75 && setup.count(.clear) == 0)
    }

    @Test func leavingOutTheBackgroundColor() {
        let setup = setupWithSquare()
        setup.settings.background = .white
        setup.settings.selectionOmitsBackground = true
        setup.drag((4, 4), (9, 9))
        setup.drag((6, 6), (7, 7))
        #expect(setup.image[5, 5] == .clear, "the white edge doesn't come along")
        #expect(setup.count(red) == 25)
    }

    @Test func deletingAndDeselecting() {
        let setup = setupWithSquare()
        setup.drag((5, 5), (9, 9))
        setup.drag((30, 20))
        #expect(setup.tools.selection == nil, "a click outside deselects")
        #expect(!setup.tools.deleteSelection())
        setup.tools.selectAll()
        #expect(setup.tools.deleteSelection())
        #expect(setup.count(.clear) == 1200)
    }

    @Test func pastingMakesAMovableSelection() {
        let setup = Setup(.brush)
        #expect(setup.tools.paste(Bitmap(width: 60, height: 4, fill: red), at: CGPoint(x: 0, y: 0)))
        #expect(setup.settings.tool == .selection && setup.count(red) == 160)
        #expect(setup.undo.undoActionName == "Paste")
        setup.drag((1, 1), (-19, 11))
        #expect(setup.count(red) == 160 && setup.image[39, 10] == red && setup.image[0, 0] == .white)
        #expect(setup.tools.selectedPixels?.width == 60)
    }

    @Test func deletingASelectionThatIsPartlyOutside() {
        let setup = setupWithSquare()
        setup.drag((5, 5), (9, 9))
        setup.drag((6, 6), (-1, 6))
        #expect(setup.tools.deleteSelection())
        #expect(setup.count(red) == 0 && setup.count(.clear) == 25)
    }

    @Test func copyingKeepsTransparency() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let setup = setupWithSquare()
        #expect(!setup.canvas.copySelection(to: pasteboard), "nothing is selected")
        setup.document.perform("Hole") { $0.draw { $0[6, 6] = .clear; return $0.bounds } }
        setup.drag((5, 5), (9, 9))
        #expect(setup.canvas.copySelection(to: pasteboard))
        let selected = setup.tools.selectedPixels
        #expect(CanvasView.pixels(on: pasteboard) == selected)
        let tiff = try #require(pasteboard.data(forType: .tiff))
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)
        #expect(CanvasView.pixels(on: pasteboard) == selected)
    }

    @Test func otherCommandsEndAMove() {
        let setup = setupWithSquare()
        setup.drag((5, 5), (9, 9))
        setup.drag((6, 6), (16, 6))
        setup.document.perform("Fill") { $0.draw { $0.fill($0.bounds, with: blue); return $0.bounds } }
        // The selection now holds what is there, not the old red square.
        setup.drag((16, 6), (17, 6))
        #expect(setup.count(red) == 0)
    }

    @Test func toolsWorkOnMovedLayers() {
        var contents = PaintDocument(size: small, background: .clear)
        contents.update(contents.activeLayerID) { $0.transform.x = 10 }
        let setup = Setup(.rectangle, contents: contents)
        setup.settings.fillStyle = .fill
        setup.drag((15, 5), (19, 9))
        #expect(setup.image[15, 5] == red && setup.count(red) == 25)
        setup.settings.tool = .selection
        setup.drag((15, 5), (19, 9))
        setup.drag((15, 5), (25, 5))
        #expect(setup.image[25, 5] == red && setup.count(red) == 25)
    }

    // MARK: Keyboard and menus

    @Test func optionWithArrowsChangesTheWidth() throws {
        let setup = Setup(.brush)
        func press(_ key: Int) throws {
            let character = String(UnicodeScalar(UInt16(key))!)
            setup.canvas.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.option, .function, .numericPad], timestamp: 0,
                windowNumber: 0, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: 0)))
        }
        try press(NSUpArrowFunctionKey)
        try press(NSUpArrowFunctionKey)
        #expect(setup.settings.width == 3)
        for _ in 0..<5 { try press(NSDownArrowFunctionKey) }
        #expect(setup.settings.width == 1)
    }

    @Test func theCanvasMenuWorksOnTheCanvasAndItsWindow() throws {
        let controller = DocumentWindowController(document: makeDocument(), settings: makeSettings())
        for item in MainMenu.canvas().items where !item.isSeparatorItem {
            let action = try #require(item.action)
            #expect(controller.canvas.responds(to: action) || controller.responds(to: action), "\(item.title)")
        }
    }

    // MARK: Everything

    @Test(arguments: Tool.allCases)
    func everyToolHasItsOwnKeyAndSymbol(tool: Tool) {
        #expect(NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: nil) != nil)
        #expect(Tool.allCases.count { $0.key == tool.key } == 1)
        #expect(tool.key != "x", "x swaps the colors")
    }
}

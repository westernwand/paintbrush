// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing
@testable import PaintCore

private let size = PixelSize(width: 16, height: 12)
private let red = Pixel(red: 255, green: 0, blue: 0)

private func layer(_ name: String, fill: Pixel = .clear) -> Layer {
    Layer(name: name, content: .raster(Bitmap(size: size, fill: fill)))
}

extension PaintDocument {
    fileprivate mutating func paint(_ rect: PixelRect, _ pixel: Pixel) {
        update(activeLayerID) { $0.modifyBitmap { $0.fill(rect, with: pixel) } }
    }
}

@Test func drawingUndoesAndRedoes() {
    let start = PaintDocument(size: size)
    var editor = DocumentEditor(start)
    let rect = PixelRect(x: 3, y: 2, width: 4, height: 5)
    #expect(editor.perform("Brush") { $0.paint(rect, red) } == rect)
    let painted = editor.document
    #expect(editor.undoName == "Brush")
    #expect(editor.undo() == rect)
    #expect(editor.document == start)
    #expect(!editor.canUndo && editor.redoName == "Brush")
    #expect(editor.redo() == rect)
    #expect(editor.document == painted)
}

@Test func aDragIsOneStep() {
    let start = PaintDocument(size: size)
    var editor = DocumentEditor(start)
    editor.beginStep("Brush")
    for x in 0..<5 { editor.modify { $0.paint(PixelRect(x: x, y: x, width: 1, height: 1), red) } }
    #expect(!editor.canUndo && editor.undo() == nil)
    #expect(editor.endStep() == PixelRect(x: 0, y: 0, width: 5, height: 5))
    editor.undo()
    #expect(editor.document == start)
    #expect(!editor.canUndo)
}

@Test func cancellingRestoresTheDocumentAndKeepsRedo() {
    var editor = DocumentEditor(PaintDocument(size: size))
    editor.perform("Brush") { $0.paint(PixelRect(x: 0, y: 0, width: 1, height: 1), red) }
    editor.undo()
    let before = editor.document
    editor.beginStep("Line")
    editor.modify { $0.paint(PixelRect(x: 2, y: 2, width: 3, height: 1), red) }
    #expect(editor.cancelStep() == PixelRect(x: 2, y: 2, width: 3, height: 1))
    #expect(editor.document == before)
    #expect(editor.redoName == "Brush")
}

@Test func beginningAStepEndsTheOpenOne() {
    var editor = DocumentEditor(PaintDocument(size: size))
    editor.beginStep("Brush")
    editor.modify { $0.paint(PixelRect(x: 0, y: 0, width: 1, height: 1), red) }
    editor.perform("Add Layer") { $0.add(layer("A")) }
    #expect(!editor.modify { $0.paint($0.bounds, red) })
    #expect(editor.undoName == "Add Layer")
    editor.undo()
    #expect(editor.undoName == "Brush")
}

@Test func stepsThatChangeNothingAreNotRecorded() {
    var editor = DocumentEditor(PaintDocument(size: size))
    editor.perform("Brush") { $0.paint(PixelRect(x: 0, y: 0, width: 1, height: 1), red) }
    editor.undo()
    #expect(editor.perform("Fill") { $0.paint($0.bounds, .white) }.isEmpty)
    #expect(!editor.canUndo && editor.canRedo)
    editor.perform("Fill") { $0.paint($0.bounds, .black) }
    #expect(!editor.canRedo)
}

@Test func activatingALayerIsNotAStep() {
    var editor = DocumentEditor(PaintDocument(size: size))
    let bottom = editor.document.activeLayerID
    editor.perform("Add Layer") { $0.add(layer("A")) }
    editor.activate(bottom)
    editor.perform("Brush") { $0.paint($0.bounds, red) }
    editor.undo()
    #expect(editor.document.activeLayerID == bottom)
    #expect(editor.undoName == "Add Layer")
}

@Test func invisibleChangesNeedNoRedraw() {
    var editor = DocumentEditor(PaintDocument(size: size))
    let id = editor.document.activeLayerID
    #expect(editor.perform("Rename") { $0.update(id) { $0.name = "Sky" } }.isEmpty)
    #expect(editor.canUndo)
    editor.undo()
    #expect(editor.document.activeLayer.name == "Background")
}

@Test func failedCommandsLeaveNoTrace() {
    struct Failure: Error {}
    var editor = DocumentEditor(PaintDocument(size: size))
    let before = editor.document
    #expect(throws: Failure.self) {
        try editor.perform("Paste") {
            $0.paint($0.bounds, red)
            throw Failure()
        }
    }
    #expect(editor.document == before)
    #expect(!editor.canUndo && !editor.isInStep)
}

@Test func oldStepsAreForgottenAtTheMemoryLimit() {
    // Each step stores about one full layer: 16 * 12 * 4 = 768 bytes, plus its runs.
    var editor = DocumentEditor(PaintDocument(size: size), memoryLimit: 2500)
    for i in 1...6 {
        editor.perform("Fill \(i)") { $0.paint($0.bounds, Pixel(red: UInt8(i), green: 0, blue: 0)) }
    }
    var undone: [String] = []
    while let name = editor.undoName {
        undone.append(name)
        editor.undo()
    }
    #expect(undone == ["Fill 6", "Fill 5"])

    var tiny = DocumentEditor(PaintDocument(size: size), memoryLimit: 0)
    tiny.perform("One") { $0.paint($0.bounds, red) }
    tiny.perform("Two") { $0.paint($0.bounds, .black) }
    #expect(tiny.undoName == "Two")
    tiny.undo()
    #expect(!tiny.canUndo)
}

@Test func patchesStoreOnlyTheChangedRunOfEachRow() throws {
    let before = Bitmap(width: 1000, height: 1000)
    var after = before
    for i in 0..<1000 { after[i, i] = red }
    let patch = try #require(BitmapPatch(from: before, to: after))
    #expect(patch.bounds == after.bounds)
    #expect(patch.byteCount < 40_000)
    var copy = before
    patch.apply(to: &copy)
    #expect(copy == after)
    #expect(BitmapPatch(from: before, to: before) == nil)
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Runs random edits, then undoes and redoes them all. Every state must come back
/// exactly, and redrawing only the reported area must match a full redraw.
@Test(arguments: 1...20)
func randomHistoriesReplayExactly(seed: UInt64) {
    var random = SeededGenerator(state: seed)
    var editor = DocumentEditor(PaintDocument(size: size))
    var image = Compositor.flatten(editor.document)
    var states = [editor.document]

    func check(_ area: PixelRect, _ action: String) {
        if image.size == editor.document.size {
            Compositor.redraw(editor.document, in: &image, area: area)
        } else {
            #expect(area == editor.document.bounds, "\(action): a resize redraws everything")
            image = Compositor.flatten(editor.document)
        }
        #expect(image == Compositor.flatten(editor.document), "\(action): stale pixels")
    }

    for _ in 0..<40 {
        let before = editor.document
        let area = editor.perform("Edit") { doc in
            for _ in 0..<Int.random(in: 1...2, using: &random) { randomEdit(&doc, &random) }
        }
        if editor.document.layers != before.layers || editor.document.size != before.size {
            states.append(editor.document)
        }
        check(area, "edit")
    }

    func same(_ a: PaintDocument, _ b: PaintDocument) -> Bool { a.size == b.size && a.layers == b.layers }
    for state in states.dropLast().reversed() {
        guard let area = editor.undo() else { Issue.record("Ran out of undo steps"); return }
        #expect(same(editor.document, state))
        check(area, "undo")
    }
    #expect(!editor.canUndo)
    for state in states.dropFirst() {
        guard let area = editor.redo() else { Issue.record("Ran out of redo steps"); return }
        #expect(same(editor.document, state))
        check(area, "redo")
    }
    #expect(!editor.canRedo)
}

private func randomEdit(_ doc: inout PaintDocument, _ random: inout SeededGenerator) {
    let id = doc.layers.randomElement(using: &random)!.id
    let color = Pixel(
        red: .random(in: 0...255, using: &random), green: .random(in: 0...255, using: &random),
        blue: .random(in: 0...255, using: &random), alpha: .random(in: 0...255, using: &random))
    let rect = PixelRect(
        x: .random(in: -2...14, using: &random), y: .random(in: -2...10, using: &random),
        width: .random(in: 1...8, using: &random), height: .random(in: 1...8, using: &random))
    switch Int.random(in: 0..<12, using: &random) {
    case 0...3:
        doc.update(id) { $0.modifyBitmap { $0.fill(rect, with: color) } }
    case 4:
        doc.add(Layer(name: "New", content: .raster(
            Bitmap(width: rect.width, height: rect.height, fill: color))))
    case 5:
        doc.remove(id)
    case 6:
        doc.move(id, to: .random(in: 0...4, using: &random))
    case 7, 8:
        let transform = LayerTransform(
            x: .random(in: -4...8, using: &random), y: .random(in: -4...8, using: &random),
            scaleX: .random(in: -2...2, using: &random), scaleY: .random(in: 0.3...2, using: &random),
            rotation: .random(in: 0...7, using: &random),
            resampling: Resampling.allCases.randomElement(using: &random)!)
        doc.update(id) { $0.transform = transform }
    case 9:
        let mode = BlendMode.allCases.randomElement(using: &random)!
        let opacity = Double.random(in: 0...1, using: &random)
        doc.update(id) { $0.blendMode = mode; $0.opacity = opacity }
    case 10:
        doc.update(id) { $0.isVisible.toggle() }
    default:
        let resized = PixelSize(
            width: .random(in: 10...20, using: &random), height: .random(in: 10...20, using: &random))
        doc = PaintDocument(size: resized, layers: doc.layers)!
        doc.update(id) { $0.content = .raster(Bitmap(size: resized, fill: color)) }
    }
}

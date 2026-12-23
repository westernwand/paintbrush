// Part of wpaint.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
import UniformTypeIdentifiers
@testable import wpaint

let red = Pixel(red: 255, green: 0, blue: 0)
let small = PixelSize(width: 40, height: 30)

func makeDocument(_ contents: PaintDocument = PaintDocument(size: small)) -> ImageDocument {
    _ = NSApplication.shared
    let document = ImageDocument()
    document.replaceContents(contents)
    return document
}

/// Empty settings for one test. They are kept in a file in the temporary folder, because
/// macOS never deletes the files of named settings from the user's Preferences folder.
func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
    let path = NSTemporaryDirectory() + "wpaintTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: path)!
    defer {
        defaults.removePersistentDomain(forName: path)
        try? FileManager.default.removeItem(atPath: path + ".plist")
    }
    try body(defaults)
}

func makeSettings(_ tool: Tool = .brush, width: Int = 1) -> ToolSettings {
    let settings = ToolSettings()
    settings.tool = tool
    settings.foreground = red
    settings.width = width
    return settings
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite(.serialized)
struct AppTests {
    @Test func paintingUndoesAndRedoes() throws {
        let document = makeDocument()
        let canvas = CanvasView(document: document, settings: makeSettings())
        #expect(canvas.tools.mouseDown(at: CGPoint(x: 2.5, y: 3.9)))
        canvas.tools.mouseDragged(to: CGPoint(x: 9.1, y: 3.2))
        canvas.tools.mouseUp()
        #expect(document.flattened[2, 3] == red && document.flattened[9, 3] == red)
        #expect(document.flattened[10, 3] == .white)

        let undo = try #require(document.undoManager)
        #expect(undo.undoActionName == "Brush")
        undo.undo()
        #expect(document.flattened == Bitmap(width: 40, height: 30, fill: .white))
        #expect(undo.redoActionName == "Brush" && !undo.canUndo)
        undo.redo()
        #expect(document.flattened[5, 3] == red)
        #expect(undo.canUndo && undo.undoActionName == "Brush")
    }

    @Test func theEraserMakesPixelsTransparent() {
        let document = makeDocument()
        let canvas = CanvasView(document: document, settings: makeSettings(.eraser))
        #expect(canvas.tools.mouseDown(at: CGPoint(x: 1, y: 1)))
        canvas.tools.mouseUp()
        #expect(document.flattened[1, 1] == .clear)
    }

    @Test func lockedLayersCannotBePainted() {
        var contents = PaintDocument(size: small)
        contents.update(contents.activeLayerID) { $0.isLocked = true }
        let document = makeDocument(contents)
        let canvas = CanvasView(document: document, settings: makeSettings())
        #expect(!canvas.tools.mouseDown(at: CGPoint(x: 1, y: 1)))
        #expect(!document.undoManager!.canUndo)
    }

    @Test func paintingFollowsAMovedLayer() {
        var contents = PaintDocument(size: small)
        contents.update(contents.activeLayerID) { $0.transform.x = 10 }
        let document = makeDocument(contents)
        let canvas = CanvasView(document: document, settings: makeSettings())
        _ = canvas.tools.mouseDown(at: CGPoint(x: 15, y: 5))
        canvas.tools.mouseUp()
        #expect(document.flattened[15, 5] == red)
        #expect(document.flattened[9, 5] == .clear, "the layer looks as it did")
        let layer = document.contents.activeLayer
        let pixel = layer.pixel(at: CGPoint(x: 15.5, y: 5.5))
        #expect(pixel.map { layer.bitmap[$0.x, $0.y] } == red)
    }

    @Test func changingNothingAddsNoUndoStep() {
        let document = makeDocument()
        #expect(!document.perform("Nothing") { _ in })
        #expect(!document.undoManager!.canUndo)
        // A change that can't be seen still counts.
        #expect(document.perform("Rename") { $0.update($0.activeLayerID) { $0.name = "Sky" } })
        #expect(document.undoManager!.canUndo)
    }

    @Test func theCanvasFollowsTheImageSize() {
        let document = makeDocument()
        let canvas = CanvasView(document: document, settings: makeSettings())
        document.perform("Resize") { $0 = PaintDocument(size: PixelSize(width: 50, height: 60)) }
        #expect(canvas.frame.size == NSSize(width: 50, height: 60))
        document.undoManager!.undo()
        #expect(canvas.frame.size == NSSize(width: 40, height: 30))
    }

    @Test func savingAndReopening() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Test.wpaint")
        let document = makeDocument()
        document.perform("Fill") { $0.draw { $0.floodFill(from: PixelPoint(x: 0, y: 0), with: .color(red)) } }
        let type = UTType.wpaintProject.identifier
        try document.write(to: url, ofType: type)

        let reopened = ImageDocument()
        try reopened.read(from: url, ofType: type)
        #expect(reopened.contents == document.contents)
        #expect(reopened.flattened[7, 7] == red)
    }

    @Test func savingKeepsAnOpenEdit() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Test.wpaint")
        let document = makeDocument()
        let canvas = CanvasView(document: document, settings: makeSettings(.curve))
        let type = UTType.wpaintProject.identifier
        try await document.save(to: url, ofType: type, for: .saveAsOperation)

        #expect(canvas.tools.mouseDown(at: CGPoint(x: 2, y: 3)))
        canvas.tools.mouseDragged(to: CGPoint(x: 20, y: 3))
        canvas.tools.mouseUp()
        #expect(document.isInStep)
        // This froze while the app saved changes by itself.
        document.save(nil)
        for _ in 0..<100 where document.isDocumentEdited { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!document.isDocumentEdited)
        let reopened = ImageDocument()
        try reopened.read(from: url, ofType: type)
        #expect(reopened.flattened[10, 3] == red)
    }

    @Test func onlyTheUserSavesTheFile() {
        #expect(!ImageDocument.autosavesInPlace)
        #expect(DocumentController().autosavingDelay > 0, "keeps a copy for crashes")
        let panel = NSSavePanel()
        panel.isExtensionHidden = true
        #expect(makeDocument().prepareSavePanel(panel) && !panel.isExtensionHidden)
    }

    @Test func projectsAreKnownByTheirExtension() throws {
        // The old app may still be installed, and macOS then says the files are its own.
        let ours = UTType.wpaintProject.identifier
        for name in ["Test.wpaint", "Test.WPAINT"] {
            #expect(try DocumentController().typeForContents(of: URL(filePath: "/tmp/\(name)")) == ours)
        }
        #expect(UTType.wpaintProjects.first == .wpaintProject)
        #expect(ImageDocument().writableTypes(for: .saveAsOperation) == [ours])
    }

    @Test(arguments: ExportFormat.allCases)
    func exportingAndImporting(format: ExportFormat) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ext = format == .openRaster ? "ora" : try #require(format.type.preferredFilenameExtension)
        let url = folder.appending(path: "My picture.\(ext)")
        let document = makeDocument(PaintDocument(size: small, background: red))
        let options = ExportOptions()
        options.format = format
        try document.export(to: url, options: options)

        let imported = ImageDocument()
        try imported.importFile(at: url)
        #expect(imported.contents.size == small)
        #expect(imported.flattened[5, 5].r > 245 && imported.flattened[5, 5].g < 10)
        #expect(imported.displayName == "My picture")
        #expect(imported.fileURL == nil, "saving must not replace the original")
    }

    @Test func theDialogRemembersItsChoices() throws {
        withDefaults { defaults in
            #expect(NewImageDialog.Choices.load(from: defaults) == NewImageDialog.Choices())
            let choices = NewImageDialog.Choices(width: 12, height: 34, background: .transparent)
            choices.save(to: defaults)
            #expect(NewImageDialog.Choices.load(from: defaults) == choices)
            #expect(choices.document(backgroundColor: red).activeLayer.bitmap[0, 0] == .clear)
            defaults.set(0, forKey: "NewImageWidth")
            #expect(NewImageDialog.Choices.load(from: defaults).width == 800)
        }
    }

    @Test func newImagePresets() {
        let copied = PixelSize(width: 123, height: 45)
        let model = NewImageDialog.Model(choices: .init(), color: .white, clipboardSize: copied)
        #expect(model.preset == PixelSize(width: 800, height: 600))
        model.choices.width = 801
        #expect(model.preset == nil, "custom")
        model.preset = copied
        #expect(model.choices.size == copied && model.preset == copied)
        model.preset = nil
        #expect(model.choices.size == copied, "choosing Custom keeps the size")
    }

    @Test func colorsSurviveTheColorPicker() {
        for pixel in [red, .white, .clear, Pixel(red: 10, green: 200, blue: 30, alpha: 100)] {
            #expect(Pixel(pixel.color) == pixel)
        }
    }

    @Test func zoomingAndCentering() throws {
        let document = makeDocument()
        let controller = DocumentWindowController(document: document, settings: makeSettings())
        let scrollView = controller.scrollView
        controller.window!.layoutIfNeeded()
        #expect(scrollView.magnification == 1)
        let visible = scrollView.contentView.bounds
        #expect(abs(visible.midX - 20) <= 1 && abs(visible.midY - 15) <= 1, "centred")

        scrollView.zoomIn(nil)
        #expect(scrollView.magnification == 1.5)
        scrollView.zoomOut(nil)
        scrollView.zoomOut(nil)
        #expect(abs(scrollView.magnification - 0.67) < 0.001)
        scrollView.zoomToFit(nil)
        #expect(scrollView.magnification > 5)
        scrollView.setZoom(1000)
        #expect(scrollView.magnification == 32)
        #expect(controller.window!.subtitle == "40 × 30, 3200%")
    }

    @Test func closingADocumentFreesItsMemory() async throws {
        weak var closed: ImageDocument?
        autoreleasepool {
            let document = makeDocument()
            document.makeWindowControllers()
            _ = document.windowControllers[0].window
            closed = document
            document.close()
        }
        // AppKit finishes closing the window a moment later.
        for _ in 0..<100 where closed != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(closed == nil)
    }
}

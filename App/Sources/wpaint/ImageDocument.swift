// Part of wpaint.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import SwiftUI
import UniformTypeIdentifiers

/// An open project. It owns the image and its undo history, and tells its canvas what
/// to redraw.
final class ImageDocument: NSDocument {
    private var editor = DocumentEditor(PaintDocument(size: PixelSize(width: 800, height: 600)))
    /// The image as it looks on the canvas, kept up to date with the document.
    private(set) var flattened = Bitmap(width: 800, height: 600, fill: .white)
    private let projectFile = ProjectFile()
    private var importNotes: Set<OpenRasterFile.Note> = []

    /// Called with the canvas area to redraw after every change.
    var onChange: ((PixelRect) -> Void)?
    /// Called when layers may have changed, but not during a drag.
    var onLayersChange: (() -> Void)?
    /// Called before a menu command changes the document, so that tools can finish.
    var willPerformCommand: (() -> Void)?
    var willUndoOrRedo: (() -> Void)?
    var didUndoOrRedo: (() -> Void)?

    var contents: PaintDocument { editor.document }

    /// The file only changes when the user saves. Closing or quitting asks about unsaved
    /// changes. `DocumentController` has AppKit keep a separate copy, in case of a crash.
    nonisolated override static var autosavesInPlace: Bool { false }

    /// Always saves as our own type, though the app also opens the one it used to have.
    nonisolated override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        [UTType.wpaintProject.identifier]
    }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    override func showWindows() {
        super.showWindows()
        showImportNotes()
    }

    /// Starts over with other contents and no undo history.
    func replaceContents(_ contents: PaintDocument) {
        let contents = contents.coveringCanvas()
        editor = DocumentEditor(contents)
        flattened = Compositor.flatten(contents)
        undoManager?.removeAllActions()
        onChange?(contents.bounds)
        onLayersChange?()
    }

    /// Makes a layer the one that tools draw into. This can't be undone, as it isn't a
    /// change to the image.
    func activate(_ id: Layer.ID) {
        editor.activate(id)
        onLayersChange?()
    }

    // MARK: Editing

    /// Makes a change as one undo step. Returns false if nothing changed.
    @discardableResult
    func perform(_ name: String, _ change: (inout PaintDocument) -> Void) -> Bool {
        willPerformCommand?()
        beginStep(name)
        editor.modify(change)
        let area = editor.document.bounds
        let changed = finishStep()
        if let changed, !changed.isEmpty { redraw(changed.intersection(area)) }
        return changed != nil
    }

    /// Starts a step made of several changes, such as a brush stroke.
    func beginStep(_ name: String) {
        endStep()
        editor.beginStep(name)
        stepName = name
    }

    /// Draws on the active layer within the open step, and updates the canvas.
    func draw(_ body: (inout Bitmap) -> PixelRect) {
        var area: PixelRect?
        editor.modify { area = $0.draw(body) }
        if let area { redraw(area) }
    }

    /// Changes a layer within the open step, and updates the canvas.
    func updateLayer(_ id: Layer.ID, _ change: (inout Layer) -> Void) {
        var area: PixelRect?
        editor.modify { area = $0.update(id, change) }
        if let area { redraw(area) }
    }

    /// Changes the whole image within the open step.
    func changeImage(_ change: (inout PaintDocument) -> Void) {
        editor.modify(change)
        redraw(contents.bounds)
    }

    /// Adds a layer within the open step.
    func addLayer(_ layer: Layer) {
        editor.modify { $0.add(layer) }
        redraw(layer.canvasBounds.intersection(contents.bounds))
        onLayersChange?()
    }

    var isInStep: Bool { editor.isInStep }

    func endStep() {
        finishStep()
    }

    /// Abandons the open step, and puts the canvas back as it was.
    func cancelStep() {
        redraw(editor.cancelStep())
        onLayersChange?()
    }

    private var stepName = ""

    @discardableResult
    private func finishStep() -> PixelRect? {
        guard let area = editor.endStep() else { return nil }
        if let undoManager {
            // The editor may have forgotten old steps to save memory. This makes the
            // Undo menu forget them too.
            undoManager.levelsOfUndo = editor.undoCount
            // Each step is its own group. Grouping by event would join quick steps.
            undoManager.groupsByEvent = false
            undoManager.beginUndoGrouping()
            undoManager.registerUndo(withTarget: self) { $0.undoStep() }
            undoManager.setActionName(stepName)
            undoManager.endUndoGrouping()
        }
        onLayersChange?()
        return area
    }

    private func undoStep() {
        willUndoOrRedo?()
        guard let name = editor.undoName, let area = editor.undo() else { return }
        undoManager?.registerUndo(withTarget: self) { $0.redoStep() }
        undoManager?.setActionName(name)
        redraw(area)
        didUndoOrRedo?()
        onLayersChange?()
    }

    private func redoStep() {
        willUndoOrRedo?()
        guard let name = editor.redoName, let area = editor.redo() else { return }
        undoManager?.registerUndo(withTarget: self) { $0.undoStep() }
        undoManager?.setActionName(name)
        redraw(area)
        didUndoOrRedo?()
        onLayersChange?()
    }

    private func redraw(_ area: PixelRect) {
        if flattened.size == contents.size {
            Compositor.redraw(contents, in: &flattened, area: area)
        } else {
            flattened = Compositor.flatten(contents)
        }
        onChange?(area)
    }

    // MARK: Files

    // A curve or transform may still be open for adjustments. Keep it before anything that
    // the user expects to include it. The copy for crashes leaves it out.

    /// Keeps the copy for crashes out of sight. AppKit would put it next to the user's file.
    override func autosave(
        withImplicitCancellability isCancellable: Bool, completionHandler: @escaping ((any Error)?) -> Void
    ) {
        if fileURL != nil, autosavedContentsFileURL == nil,
            let folder = try? FileManager.default.url(
                for: .autosavedInformationDirectory, in: .userDomainMask, appropriateFor: nil, create: true) {
            autosavedContentsFileURL = folder.appending(path: "wpaint \(UUID().uuidString).wpaint")
        }
        super.autosave(withImplicitCancellability: isCancellable, completionHandler: completionHandler)
    }

    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.isExtensionHidden = false
        return super.prepareSavePanel(savePanel)
    }

    override func save(_ sender: Any?) {
        willPerformCommand?()
        super.save(sender)
    }

    override func duplicate(_ sender: Any?) {
        willPerformCommand?()
        super.duplicate(sender)
    }

    override func canClose(
        withDelegate delegate: Any, shouldClose: Selector?, contextInfo: UnsafeMutableRawPointer?
    ) {
        willPerformCommand?()
        super.canClose(withDelegate: delegate, shouldClose: shouldClose, contextInfo: contextInfo)
    }

    override func fileWrapper(ofType typeName: String) throws -> FileWrapper {
        // Leave out text or a curve that is still being placed.
        try projectFile.write(editor.settledDocument)
    }

    // AppKit marks reading as safe on any thread, but only reads in the background for
    // classes that ask for it, and this one doesn't.
    nonisolated override func read(from fileWrapper: FileWrapper, ofType typeName: String) throws {
        nonisolated(unsafe) let fileWrapper = fileWrapper
        try MainActor.assumeIsolated {
            replaceContents(try projectFile.read(fileWrapper))
        }
    }

    /// Loads another kind of image into this untitled document.
    func importFile(at url: URL) throws {
        let data = try Data(contentsOf: url)
        if ExportFormat(fileExtension: url.pathExtension) == .openRaster {
            let imported = try OpenRasterFile.read(data)
            replaceContents(imported.document)
            importNotes = imported.notes
        } else {
            replaceContents(PaintDocument(image: try ImageFile.decode(data)))
        }
        displayName = url.deletingPathExtension().lastPathComponent
    }

    /// Explains anything that an imported file had to lose.
    private func showImportNotes() {
        guard !importNotes.isEmpty, let window = windowControllers.first?.window else { return }
        let alert = NSAlert()
        alert.messageText = "Some parts of this image were changed to open it"
        alert.informativeText = importNotes.map(\.explanation).sorted().joined(separator: "\n")
        importNotes = []
        alert.beginSheetModal(for: window)
    }

    @objc func exportImage(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        willPerformCommand?()
        let options = ExportOptions(defaults: .standard)
        let panel = NSSavePanel()
        panel.title = "Export"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = (displayName as NSString).deletingPathExtension
        let accessory = NSHostingView(rootView: ExportOptionsView(options: options, layerCount: contents.layers.count))
        accessory.frame.size = accessory.fittingSize
        panel.accessoryView = accessory
        // The panel gives the file the format's extension.
        panel.allowedContentTypes = [options.format.type]
        options.onFormatChange = { [weak panel, weak options] in
            guard let panel, let options else { return }
            panel.allowedContentTypes = [options.format.type]
        }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try export(to: url, options: options)
                options.save(to: .standard)
            } catch {
                presentError(error, modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
            }
        }
    }

    func export(to url: URL, options: ExportOptions, background: Pixel = ToolSettings.shared.background) throws {
        try options.data(for: editor.settledDocument, background: background).write(to: url, options: .atomic)
    }

    // MARK: Printing

    override func printOperation(withSettings settings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        willPerformCommand?()
        let info = printInfo.copy() as! NSPrintInfo
        info.dictionary().addEntries(from: settings)
        return PrintView.operation(for: flattened, info: info, title: displayName)
    }
}

extension PaintDocument {
    /// Gives every layer pixels for the whole canvas, so that tools can draw anywhere.
    fileprivate func coveringCanvas() -> PaintDocument {
        var result = self
        for layer in layers {
            let covering = layer.covering(size)
            if covering != layer { result.update(layer.id) { $0 = covering } }
        }
        return result
    }
}

extension OpenRasterFile.Note {
    fileprivate var explanation: String {
        switch self {
        case .mergedGroup: "• A layer group was merged into one layer."
        case .replacedBlendMode: "• A blend mode that isn’t available was changed to Normal."
        case .skippedContent: "• Content that isn’t made of pixels was left out."
        }
    }
}

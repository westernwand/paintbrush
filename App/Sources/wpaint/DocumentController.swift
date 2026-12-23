// Part of wpaint.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import UniformTypeIdentifiers

/// Creates and opens documents.
///
/// Projects open normally. Other images are imported: they open as a new, untitled
/// project, so that saving can never flatten layers into the original file.
final class DocumentController: NSDocumentController {
    override init() {
        super.init()
        // Keep a copy of unsaved changes, away from the user's file, to bring back after a
        // crash. AppKit deletes it once the document is saved or closed.
        autosavingDelay = 15
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var defaultType: String? { UTType.wpaintProject.identifier }

    /// Goes by the extension, as another app may have declared its own type for it.
    override func typeForContents(of url: URL) throws -> String {
        if url.pathExtension.lowercased() == "wpaint" { return UTType.wpaintProject.identifier }
        return try super.typeForContents(of: url)
    }

    override func newDocument(_ sender: Any?) {
        guard let document = NewImageDialog.run() else { return }
        do {
            try open(document)
        } catch {
            presentError(error)
        }
    }

    /// Makes a copied image into a new project.
    func newFromClipboard() {
        guard let image = CanvasView.pixels(on: .general) else { return NSSound.beep() }
        do {
            // It isn't saved anywhere yet, so closing it should ask.
            try open(PaintDocument(image: image)).updateChangeCount(.changeDone)
        } catch {
            presentError(error)
        }
    }

    /// Shows a new, untitled document.
    @discardableResult
    func open(_ contents: PaintDocument) throws -> ImageDocument {
        let document = try makeUntitledDocument(ofType: UTType.wpaintProject.identifier) as! ImageDocument
        document.replaceContents(contents)
        addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        return document
    }

    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        let type = try typeForContents(of: url)
        guard type != UTType.wpaintProject.identifier else {
            return try super.makeDocument(withContentsOf: url, ofType: type)
        }
        let document = try makeUntitledDocument(ofType: UTType.wpaintProject.identifier) as! ImageDocument
        try document.importFile(at: url)
        return document
    }
}

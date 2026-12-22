// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import UniformTypeIdentifiers

/// Creates and opens documents.
///
/// Projects open normally. Other images are imported: they open as a new, untitled
/// project, so that saving can never flatten layers into the original file.
final class DocumentController: NSDocumentController {
    override var defaultType: String? { UTType.paintbrushProject.identifier }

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
        let document = try makeUntitledDocument(ofType: UTType.paintbrushProject.identifier) as! ImageDocument
        document.replaceContents(contents)
        addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        return document
    }

    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        guard UTType(typeName)?.conforms(to: .paintbrushProject) != true else {
            return try super.makeDocument(withContentsOf: url, ofType: typeName)
        }
        let document = try makeUntitledDocument(ofType: UTType.paintbrushProject.identifier) as! ImageDocument
        try document.importFile(at: url)
        return document
    }
}

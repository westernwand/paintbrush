// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import UniformTypeIdentifiers

/// The commands in the Layer menu, and the related ones in the Edit menu.
extension DocumentWindowController {
    @objc func newLayer(_ sender: Any?) { layers.add() }
    @objc func duplicateLayer(_ sender: Any?) { layers.duplicate() }
    @objc func deleteLayer(_ sender: Any?) { layers.delete() }
    @objc func toggleLayerVisibility(_ sender: Any?) { layers.toggleVisibility(of: layers.activeID) }
    @objc func toggleLayerLock(_ sender: Any?) { layers.toggleLock(of: layers.activeID) }
    @objc func moveLayerUp(_ sender: Any?) { layers.move(by: 1) }
    @objc func moveLayerDown(_ sender: Any?) { layers.move(by: -1) }
    @objc func mergeDown(_ sender: Any?) { layers.mergeDown() }
    @objc func mergeVisible(_ sender: Any?) { layers.mergeVisible() }
    @objc func flattenImage(_ sender: Any?) { layers.flatten() }

    @objc func renameLayer(_ sender: Any?) {
        showsLayersPanel = true
        layers.renamingID = layers.activeID
    }

    @objc func freeTransform(_ sender: Any?) {
        if !canvas.tools.beginTransform() { NSSound.beep() }
        window?.makeFirstResponder(canvas)
    }

    private var visibleCenter: CGPoint {
        let visible = canvas.visibleRect
        return CGPoint(x: visible.midX, y: visible.midY)
    }

    @objc func pasteAsNewLayer(_ sender: Any?) {
        if !addLayer(from: .general) { NSSound.beep() }
    }

    /// Adds a copied image as a layer in the middle of what is visible.
    func addLayer(from pasteboard: NSPasteboard) -> Bool {
        guard let pixels = CanvasView.pixels(on: pasteboard) else { return false }
        layers.add(pixels, centeredAt: visibleCenter, as: "Paste as New Layer")
        return true
    }

    @objc func addLayerFromFile(_ sender: Any?) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose images to add as layers"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .paintbrushProject, .openRaster]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            let center = CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
            addFiles(panel.urls, centeredAt: center)
        }
    }

    /// Adds each file as a layer, and explains any that couldn't be read.
    @discardableResult
    func addFiles(_ urls: [URL], centeredAt point: CGPoint) -> Bool {
        var problem: Error?
        var added = false
        for url in urls {
            do {
                try layers.addFile(at: url, centeredAt: point)
                added = true
            } catch {
                problem = error
            }
        }
        if let problem { window?.presentError(problem) }
        return added
    }

    func validateLayerItem(_ item: NSMenuItem) -> Bool {
        let row = layers.activeRow
        switch item.action {
        case #selector(deleteLayer): return layers.canDelete
        case #selector(toggleLayerVisibility):
            item.title = row?.isVisible == false ? "Show Layer" : "Hide Layer"
            return true
        case #selector(toggleLayerLock):
            item.title = row?.isLocked == true ? "Unlock Layer" : "Lock Layer"
            return true
        case #selector(moveLayerUp): return layers.canMove(by: 1)
        case #selector(moveLayerDown): return layers.canMove(by: -1)
        case #selector(mergeDown): return layers.canMergeDown
        case #selector(mergeVisible): return layers.canMergeVisible
        case #selector(flattenImage): return layers.canFlatten
        case #selector(freeTransform): return row?.isVisible == true && row?.isLocked == false
        case #selector(pasteAsNewLayer): return NSImage.canInit(with: .general)
        default: return validateImageItem(item)
        }
    }
}

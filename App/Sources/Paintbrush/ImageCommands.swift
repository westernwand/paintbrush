// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// The commands in the Image menu, which change every layer, and the ones that turn a
/// single layer.
extension DocumentWindowController {
    private var image: ImageDocument { layers.document }

    /// Makes a change to the whole image. The selection wouldn't fit it any more.
    private func change(_ name: String, _ body: (inout PaintDocument) -> Void) {
        canvas.tools.finishPending()
        canvas.tools.deselect()
        image.perform(name, body)
    }

    @objc func resizeImage(_ sender: Any?) { askForSize(.image) }
    @objc func resizeCanvas(_ sender: Any?) { askForSize(.canvas) }

    private func askForSize(_ kind: ResizeDialog.Kind) {
        guard let window else { return }
        canvas.tools.finishPending()
        let model = ResizeDialog.Model(kind: kind, original: image.contents.size)
        ResizeDialog.show(model, on: window) { [weak self] in
            guard let self, model.canApply else { return }
            let background = canvas.tools.settings.background
            change(kind == .image ? "Image Size" : "Canvas Size") { model.apply(to: &$0, background: background) }
        }
    }

    @objc func cropToSelection(_ sender: Any?) {
        guard let area = canvas.selectedCanvasArea else { return NSSound.beep() }
        change("Crop") { document in _ = document.crop(to: area) }
    }

    @objc func flipImageHorizontal(_ sender: Any?) { change("Flip Horizontal") { $0.turn(.flipHorizontal) } }
    @objc func flipImageVertical(_ sender: Any?) { change("Flip Vertical") { $0.turn(.flipVertical) } }
    @objc func rotateImageRight(_ sender: Any?) { change("Rotate Right") { $0.turn(.right) } }
    @objc func rotateImageLeft(_ sender: Any?) { change("Rotate Left") { $0.turn(.left) } }

    @objc func flipLayerHorizontal(_ sender: Any?) { turnLayer("Flip Layer") { $0.flipTransform(horizontally: true) } }
    @objc func flipLayerVertical(_ sender: Any?) { turnLayer("Flip Layer") { $0.flipTransform(horizontally: false) } }
    @objc func rotateLayer(_ sender: Any?) { turnLayer("Rotate Layer") { $0.turnTransform() } }

    /// Turns the selection or the layer's contents in place, or whatever is already being
    /// transformed.
    private func turnLayer(_ name: String, _ body: (ToolController) -> Void) {
        let tools = canvas.tools
        let wasTransforming = tools.status.isTransforming
        guard tools.beginTransform(named: name) else { return NSSound.beep() }
        body(tools)
        if !wasTransforming { tools.finishPending() }
    }

    /// Inverts the selection, or the whole layer.
    @objc func invertColors(_ sender: Any?) {
        canvas.tools.finishPending()
        let layer = image.contents.activeLayer
        guard layer.isVisible, !layer.isLocked else { return NSSound.beep() }
        let area = canvas.tools.selection?.area ?? layer.bitmap.bounds
        image.perform("Invert Colors") { document in
            document.draw { bitmap in
                bitmap.invertColors(in: area)
                return area
            }
        }
    }

    func validateImageItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(cropToSelection): return canvas.tools.selection != nil
        case #selector(flipLayerHorizontal), #selector(flipLayerVertical), #selector(rotateLayer),
            #selector(invertColors):
            return layers.activeRow?.isVisible == true && layers.activeRow?.isLocked == false
        default: return true
        }
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The menu bar, built in code.
enum MainMenu {
    static let appName = "westernwand's Paintbrush"

    static func make() -> NSMenu {
        let main = NSMenu()
        for menu in [app(), file(), edit(), image(), layer(), format(), view(), window(), help()] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    private static func app() -> NSMenu {
        let services = NSMenu(title: "Services")
        NSApp.servicesMenu = services
        return menu(appName, [
            item("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings), ","),
            .separator(),
            submenu(services),
            .separator(),
            item("Hide \(appName)", #selector(NSApplication.hide), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications)),
            .separator(),
            item("Quit \(appName)", #selector(NSApplication.terminate), "q"),
        ])
    }

    private static func file() -> NSMenu {
        menu("File", [
            item("New…", #selector(NSDocumentController.newDocument), "n"),
            item("New from Clipboard", #selector(AppDelegate.newFromClipboard), "n", [.command, .option]),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
            // AppKit fills this in because of its Clear Menu command.
            submenu(menu("Open Recent", [
                item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments))
            ])),
            .separator(),
            item("Close", #selector(NSWindow.performClose), "w"),
            item("Save…", #selector(NSDocument.save(_:)), "s"),
            item("Duplicate", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]),
            item("Rename…", #selector(NSDocument.rename)),
            item("Move To…", #selector(NSDocument.move(_:))),
            item("Revert to Saved", #selector(NSDocument.revertToSaved)),
            .separator(),
            item("Export…", #selector(ImageDocument.exportImage), "e", [.command, .shift]),
            .separator(),
            item("Print…", #selector(NSDocument.printDocument), "p"),
        ])
    }

    private static func edit() -> NSMenu {
        menu("Edit", [
            item("Undo", #selector(CanvasView.undo), "z"),
            item("Redo", #selector(CanvasView.redo), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Copy Merged", #selector(CanvasView.copyMerged(_:)), "c", [.command, .option, .shift]),
            item("Paste", #selector(NSText.paste), "v"),
            item("Paste as New Layer", #selector(DocumentWindowController.pasteAsNewLayer), "v", [.command, .shift]),
            item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText), "v", [.command, .option, .shift]),
            item("Delete", #selector(NSText.delete)),
            .separator(),
            item("Select All", #selector(NSText.selectAll), "a"),
            item("Deselect", #selector(CanvasView.deselect), "d"),
            .separator(),
            item("Free Transform", #selector(DocumentWindowController.freeTransform), "t", [.command, .option]),
            item("Clear Image", #selector(CanvasView.clearImage)),
        ])
    }

    private static func image() -> NSMenu {
        menu("Image", [
            item("Image Size…", #selector(DocumentWindowController.resizeImage), "i", [.command, .option]),
            item("Canvas Size…", #selector(DocumentWindowController.resizeCanvas), "c", [.command, .control]),
            item("Crop to Selection", #selector(DocumentWindowController.cropToSelection), "k"),
            .separator(),
            item("Flip Horizontal", #selector(DocumentWindowController.flipImageHorizontal)),
            item("Flip Vertical", #selector(DocumentWindowController.flipImageVertical)),
            item("Rotate Right", #selector(DocumentWindowController.rotateImageRight), "r"),
            item("Rotate Left", #selector(DocumentWindowController.rotateImageLeft), "l"),
            .separator(),
            item("Invert Colors", #selector(DocumentWindowController.invertColors), "i", [.command, .shift]),
        ])
    }

    private static func layer() -> NSMenu {
        menu("Layer", [
            item("New Layer", #selector(DocumentWindowController.newLayer), "n", [.command, .shift]),
            item("Add Layer from File…", #selector(DocumentWindowController.addLayerFromFile)),
            item("Add Layer from Clipboard", #selector(DocumentWindowController.pasteAsNewLayer)),
            item("Duplicate Layer", #selector(DocumentWindowController.duplicateLayer), "j"),
            item("Rename Layer", #selector(DocumentWindowController.renameLayer)),
            item("Delete Layer", #selector(DocumentWindowController.deleteLayer)),
            .separator(),
            item("Hide Layer", #selector(DocumentWindowController.toggleLayerVisibility)),
            item("Lock Layer", #selector(DocumentWindowController.toggleLayerLock)),
            .separator(),
            item("Flip Layer Horizontal", #selector(DocumentWindowController.flipLayerHorizontal)),
            item("Flip Layer Vertical", #selector(DocumentWindowController.flipLayerVertical)),
            item("Rotate Layer Right", #selector(DocumentWindowController.rotateLayer)),
            .separator(),
            item("Move Up", #selector(DocumentWindowController.moveLayerUp), "]"),
            item("Move Down", #selector(DocumentWindowController.moveLayerDown), "["),
            .separator(),
            item("Merge Down", #selector(DocumentWindowController.mergeDown), "e"),
            item("Merge Visible", #selector(DocumentWindowController.mergeVisible)),
            item("Flatten Image", #selector(DocumentWindowController.flattenImage)),
        ])
    }

    /// Styles for the text being typed into the text tool's sheet.
    private static func format() -> NSMenu {
        menu("Format", [
            fontItem("Show Fonts", #selector(NSFontManager.orderFrontFontPanel), "t"),
            fontItem("Bold", #selector(NSFontManager.addFontTrait), "b", tag: Int(NSFontTraitMask.boldFontMask.rawValue)),
            fontItem("Italic", #selector(NSFontManager.addFontTrait), "i", tag: Int(NSFontTraitMask.italicFontMask.rawValue)),
            item("Underline", #selector(NSText.underline), "u"),
            fontItem("Bigger", #selector(NSFontManager.modifyFont), "", tag: Int(NSFontAction.sizeUpFontAction.rawValue)),
            fontItem("Smaller", #selector(NSFontManager.modifyFont), "", tag: Int(NSFontAction.sizeDownFontAction.rawValue)),
            .separator(),
            submenu(menu("Kern", [
                item("Use Default", #selector(NSTextView.useStandardKerning)),
                item("Use None", #selector(NSTextView.turnOffKerning)),
                item("Tighten", #selector(NSTextView.tightenKerning)),
                item("Loosen", #selector(NSTextView.loosenKerning)),
            ])),
            submenu(menu("Ligatures", [
                item("Use Default", #selector(NSTextView.useStandardLigatures)),
                item("Use None", #selector(NSTextView.turnOffLigatures)),
                item("Use All", #selector(NSTextView.useAllLigatures)),
            ])),
            submenu(menu("Baseline", [
                item("Use Default", #selector(NSText.unscript)),
                item("Superscript", #selector(NSText.superscript)),
                item("Subscript", #selector(NSText.`subscript`)),
                item("Raise", #selector(NSTextView.raiseBaseline)),
                item("Lower", #selector(NSTextView.lowerBaseline)),
            ])),
            .separator(),
            item("Show Colors", #selector(NSApplication.orderFrontColorPanel), "c", [.command, .shift]),
            item("Copy Style", #selector(NSText.copyFont), "c", [.command, .option]),
            item("Paste Style", #selector(NSText.pasteFont), "v", [.command, .option]),
            .separator(),
            submenu(menu("Spelling", [
                item("Show Spelling and Grammar", #selector(NSText.showGuessPanel), ":"),
                item("Check Now", #selector(NSText.checkSpelling), ";"),
                item("Check While Typing", #selector(NSTextView.toggleContinuousSpellChecking)),
            ])),
        ])
    }

    private static func fontItem(_ title: String, _ action: Selector, _ key: String, tag: Int = 0) -> NSMenuItem {
        let result = item(title, action, key)
        result.target = NSFontManager.shared
        result.tag = tag
        return result
    }

    /// The menu for right-clicking on the canvas.
    static func canvas() -> NSMenu {
        menu("", [
            item("Cut", #selector(CanvasView.cut)),
            item("Copy", #selector(CanvasView.copy(_:))),
            item("Paste", #selector(CanvasView.paste)),
            item("Paste as New Layer", #selector(DocumentWindowController.pasteAsNewLayer)),
            .separator(),
            item("Zoom In", #selector(DocumentWindowController.zoomIn)),
            item("Zoom Out", #selector(DocumentWindowController.zoomOut)),
            item("Actual Size", #selector(DocumentWindowController.zoomToActualSize)),
        ])
    }

    private static func view() -> NSMenu {
        menu("View", [
            item("Actual Size", #selector(DocumentWindowController.zoomToActualSize), "0"),
            item("Zoom to Fit", #selector(DocumentWindowController.zoomToFit), "9"),
            item("Zoom In", #selector(DocumentWindowController.zoomIn), "+"),
            item("Zoom Out", #selector(DocumentWindowController.zoomOut), "-"),
            .separator(),
            item("Show Layers", #selector(DocumentWindowController.toggleLayersPanel), "l", [.command, .shift]),
            item("Show Grid", #selector(DocumentWindowController.toggleGrid), "'"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.command, .control]),
        ])
    }

    private static func window() -> NSMenu {
        let result = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize), "m"),
            item("Zoom", #selector(NSWindow.performZoom)),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront)),
        ])
        NSApp.windowsMenu = result
        return result
    }

    private static func help() -> NSMenu {
        let result = menu("Help", [item("\(appName) on GitHub", #selector(AppDelegate.openWebsite))])
        NSApp.helpMenu = result
        return result
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let result = NSMenu(title: title)
        result.items = items
        return result
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let result = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        result.submenu = menu
        return result
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let result = NSMenuItem(title: title, action: action, keyEquivalent: key)
        result.keyEquivalentModifierMask = modifiers
        return result
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The menu bar, built in code.
enum MainMenu {
    static let appName = "westernwand's Paintbrush"

    static func make() -> NSMenu {
        let main = NSMenu()
        for menu in [app(), file(), edit(), view(), window(), help()] {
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
        ])
    }

    private static func edit() -> NSMenu {
        menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste), "v"),
            item("Select All", #selector(NSText.selectAll), "a"),
        ])
    }

    private static func view() -> NSMenu {
        menu("View", [
            item("Actual Size", #selector(DocumentWindowController.zoomToActualSize), "0"),
            item("Zoom to Fit", #selector(DocumentWindowController.zoomToFit), "9"),
            item("Zoom In", #selector(DocumentWindowController.zoomIn), "+"),
            item("Zoom Out", #selector(DocumentWindowController.zoomOut), "-"),
            .separator(),
            item("Show Pixel Grid", #selector(DocumentWindowController.toggleGrid), "'"),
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
        let result = menu("Help", [])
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

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class PaintApplication: NSApplication {
    /// Keeps curves and transforms that are still open. This has to happen before AppKit
    /// looks for unsaved documents, which is too early for the delegate.
    override func terminate(_ sender: Any?) {
        for document in NSDocumentController.shared.documents {
            (document as? ImageDocument)?.willPerformCommand?()
        }
        super.terminate(sender)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Report every mouse position, so that fast strokes stay smooth.
        NSEvent.isMouseCoalescingEnabled = false
        NSColorPanel.shared.showsAlpha = true
    }

    // Menu commands of our own reach the delegate, but not the document controller.
    @objc func newFromClipboard(_ sender: Any?) {
        (NSDocumentController.shared as? DocumentController)?.newFromClipboard()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(newFromClipboard) || NSImage.canInit(with: .general)
    }

    private lazy var settingsWindow = SettingsView.makeWindow()

    @objc func showSettings(_ sender: Any?) { settingsWindow.makeKeyAndOrderFront(sender) }

    static let website = URL(string: "https://github.com/westernwand/paintbrush")!

    @objc func openWebsite(_ sender: Any?) { NSWorkspace.shared.open(Self.website) }

    /// Called at launch if no documents were reopened, and when the Dock icon is clicked
    /// while no windows are open.
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // Wait until launching has finished, because the dialog blocks.
        DispatchQueue.main.async { NSDocumentController.shared.newDocument(nil) }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

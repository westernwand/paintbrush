// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import SwiftUI

final class DocumentWindowController: NSWindowController, NSToolbarDelegate, NSMenuItemValidation {
    let canvas: CanvasView
    let scrollView: CanvasScrollView

    init(document: ImageDocument, settings: ToolSettings = .shared) {
        canvas = CanvasView(document: document, settings: settings)
        scrollView = CanvasScrollView(canvas: canvas)

        // Fit the image, but stay well inside the screen.
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let image = canvas.frame.size
        let size = NSSize(
            width: min(max(image.width + 40 + ToolPalette.width, 640), screen.width * 0.85),
            height: min(max(image.height + 40, 500), screen.height * 0.8))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        let palette = NSHostingView(rootView: ToolPalette(settings: settings))
        palette.sizingOptions = []
        let content = NSView()
        for view in [palette, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            palette.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            palette.topAnchor.constraint(equalTo: content.topAnchor),
            palette.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            palette.widthAnchor.constraint(equalToConstant: ToolPalette.width),
            scrollView.leadingAnchor.constraint(equalTo: palette.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.contentMinSize = NSSize(width: 440, height: 300)
        window.tabbingMode = .automatic
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "Document")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.layoutIfNeeded()
        window.center()
        window.initialFirstResponder = canvas
        shouldCascadeWindows = true

        if image.width > scrollView.contentSize.width || image.height > scrollView.contentSize.height {
            scrollView.zoomToFit(nil)
        }
        scrollView.onZoom = { [weak self] in self?.showZoom($0) }
        showZoom(scrollView.magnification)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private func showZoom(_ zoom: CGFloat) {
        window?.subtitle = "\(Int(canvas.frame.width)) × \(Int(canvas.frame.height)), \(Int((zoom * 100).rounded()))%"
    }

    // MARK: Menu commands

    @objc func zoomIn(_ sender: Any?) { scrollView.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { scrollView.zoomOut(sender) }
    @objc func zoomToActualSize(_ sender: Any?) { scrollView.zoomToActualSize(sender) }
    @objc func zoomToFit(_ sender: Any?) { scrollView.zoomToFit(sender) }
    @objc func toggleGrid(_ sender: Any?) { canvas.showsGrid.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(zoomIn): return scrollView.magnification < scrollView.maxMagnification
        case #selector(zoomOut): return scrollView.magnification > scrollView.minMagnification
        case #selector(toggleGrid):
            item.state = canvas.showsGrid ? .on : .off
            return true
        default: return true
        }
    }

    // MARK: Toolbar

    private static let zoomItem = NSToolbarItem.Identifier("Zoom")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.zoomItem] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.zoomItem] }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard identifier == Self.zoomItem else { return nil }
        let names = ["Zoom Out", "Zoom to Fit", "Zoom In"]
        let symbols = ["minus.magnifyingglass", "arrow.up.left.and.down.right.magnifyingglass", "plus.magnifyingglass"]
        let group = NSToolbarItemGroup(
            itemIdentifier: identifier,
            images: zip(symbols, names).map { NSImage(systemSymbolName: $0, accessibilityDescription: $1)! },
            selectionMode: .momentary, labels: names, target: self, action: #selector(changeZoom))
        for (item, name) in zip(group.subitems, names) { item.toolTip = name }
        group.label = "Zoom"
        return group
    }

    @objc private func changeZoom(_ sender: NSToolbarItemGroup) {
        switch sender.selectedIndex {
        case 0: zoomOut(sender)
        case 1: zoomToFit(sender)
        default: zoomIn(sender)
        }
    }
}

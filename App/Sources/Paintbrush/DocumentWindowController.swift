// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

final class DocumentWindowController: NSWindowController, NSToolbarDelegate, NSMenuItemValidation {
    let canvas: CanvasView
    let scrollView: CanvasScrollView
    private let settings: ToolSettings

    init(document: ImageDocument, settings: ToolSettings = .shared) {
        self.settings = settings
        canvas = CanvasView(document: document, settings: settings)
        scrollView = CanvasScrollView(canvas: canvas)

        // Fit the image, but stay well inside the screen.
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let image = canvas.frame.size
        let size = NSSize(
            width: min(max(image.width + 40, 640), screen.width * 0.85),
            height: min(max(image.height + 40, 420), screen.height * 0.8))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.contentView = scrollView
        window.contentMinSize = NSSize(width: 360, height: 240)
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

    private static let toolsItem = NSToolbarItem.Identifier("Tools")
    private static let colorItem = NSToolbarItem.Identifier("Color")
    private static let widthItem = NSToolbarItem.Identifier("Width")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.toolsItem, .space, Self.colorItem, .space, Self.widthItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.toolsItem:
            let group = NSToolbarItemGroup(
                itemIdentifier: identifier,
                images: Tool.allCases.map {
                    NSImage(systemSymbolName: $0.symbolName, accessibilityDescription: $0.name)!
                },
                selectionMode: .selectOne, labels: Tool.allCases.map(\.name),
                target: self, action: #selector(chooseTool))
            group.selectedIndex = Tool.allCases.firstIndex(of: settings.tool)!
            for (item, tool) in zip(group.subitems, Tool.allCases) { item.toolTip = tool.name }
            group.label = "Tools"
            return group
        case Self.colorItem:
            let well = NSColorWell(style: .default)
            well.supportsAlpha = true
            well.color = settings.foreground.color
            well.target = self
            well.action = #selector(chooseColor)
            well.setAccessibilityLabel("Color")
            well.widthAnchor.constraint(equalToConstant: 44).isActive = true
            return item(identifier, label: "Color", view: well)
        case Self.widthItem:
            let slider = NSSlider(
                value: Double(settings.width), minValue: Double(ToolSettings.widths.lowerBound),
                maxValue: Double(ToolSettings.widths.upperBound), target: self, action: #selector(chooseWidth))
            slider.setAccessibilityLabel("Line width")
            slider.widthAnchor.constraint(equalToConstant: 140).isActive = true
            return item(identifier, label: "Line Width", view: slider)
        default:
            return nil
        }
    }

    private func item(_ identifier: NSToolbarItem.Identifier, label: String, view: NSView) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.toolTip = label
        item.view = view
        return item
    }

    @objc private func chooseTool(_ sender: NSToolbarItemGroup) {
        settings.tool = Tool.allCases[sender.selectedIndex]
    }

    @objc private func chooseColor(_ sender: NSColorWell) {
        settings.foreground = Pixel(sender.color)
    }

    @objc private func chooseWidth(_ sender: NSSlider) {
        settings.width = sender.integerValue
    }
}

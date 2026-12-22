// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// Asks for the text to place on the canvas, with any fonts, styles and colours.
final class TextEntrySheet: NSWindow {
    /// The last text that was placed, offered again next time as in the original.
    private static var lastText: NSAttributedString?

    private let textView: NSTextView
    private let completion: (NSAttributedString?) -> Void

    static func show(on window: NSWindow, color: Pixel, completion: @escaping (NSAttributedString?) -> Void) {
        let sheet = TextEntrySheet(color: color, completion: completion)
        window.beginSheet(sheet)
        sheet.makeFirstResponder(sheet.textView)
        sheet.textView.selectAll(nil)
    }

    init(color: Pixel, completion: @escaping (NSAttributedString?) -> Void) {
        self.completion = completion
        let scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as! NSTextView
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 260), styleMask: [.titled, .resizable],
            backing: .buffered, defer: true)
        isReleasedWhenClosed = false

        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFontPanel = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.setAccessibilityLabel("Text to place")
        let text = Self.lastText ?? NSAttributedString(
            string: "Text", attributes: [.font: NSFont(name: "Helvetica", size: 16) ?? .systemFont(ofSize: 16)])
        textView.textStorage?.setAttributedString(text)
        textView.textStorage?.addAttribute(
            .foregroundColor, value: color.color, range: NSRange(location: 0, length: text.length))
        textView.typingAttributes = textView.textStorage?.attributes(at: 0, effectiveRange: nil) ?? [:]
        // Keep light text readable, whatever the system's appearance.
        let c = color.components
        let isLight = Int(c.red) * 2 + Int(c.green) * 5 + Int(c.blue) > 8 * 170
        textView.drawsBackground = true
        textView.backgroundColor = isLight ? .darkGray : .white
        textView.insertionPointColor = isLight ? .white : .black

        let place = button("Place…", #selector(place))
        place.keyEquivalent = "\r"
        place.keyEquivalentModifierMask = .command
        place.bezelColor = .controlAccentColor
        place.toolTip = "Place the text on the canvas (⌘Return)"
        let cancel = button("Cancel", #selector(cancelText))
        cancel.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [
            button("Fonts…", #selector(showFonts)), button("Colors…", #selector(showColors)), spacer, cancel, place,
        ])
        let stack = NSStackView(views: [scrollView, buttons])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        contentView = stack
        scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        buttons.widthAnchor.constraint(equalTo: scrollView.widthAnchor).isActive = true
        contentMinSize = NSSize(width: 420, height: 200)
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    @objc private func showFonts(_ sender: Any?) {
        makeFirstResponder(textView)
        NSFontManager.shared.orderFrontFontPanel(sender)
    }

    @objc private func showColors(_ sender: Any?) {
        makeFirstResponder(textView)
        NSApp.orderFrontColorPanel(sender)
    }

    @objc private func place(_ sender: Any?) {
        let text = NSAttributedString(attributedString: textView.attributedString())
        if text.length > 0 { Self.lastText = text }
        finish(text)
    }

    @objc private func cancelText(_ sender: Any?) { finish(nil) }

    private func finish(_ text: NSAttributedString?) {
        sheetParent?.endSheet(self)
        orderOut(nil)
        completion(text)
    }
}

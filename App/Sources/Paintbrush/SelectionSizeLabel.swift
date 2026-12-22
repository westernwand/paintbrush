// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// Shows the size of the selection, in pixels, next to it. It lies above the zoomed
/// canvas, so its text is the same size at every zoom level.
final class SelectionSizeLabel: NSView {
    private(set) var text = ""

    private static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.white,
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("Selection size")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows a size below the bottom-right corner of the selection, but always inside
    /// the visible area. Both are in the superview's flipped coordinates.
    func show(_ size: PixelSize, near selection: NSRect, in visible: NSRect) {
        text = "\(size.width) × \(size.height)"
        setAccessibilityValue(text)
        let textSize = (text as NSString).size(withAttributes: Self.attributes)
        let label = NSSize(width: textSize.width.rounded(.up) + 12, height: textSize.height.rounded(.up) + 4)
        let limits = visible.insetBy(dx: 4, dy: 4)
        setFrameSize(label)
        setFrameOrigin(NSPoint(
            x: max(min(selection.maxX, limits.maxX) - label.width, limits.minX).rounded(),
            y: max(min(selection.maxY + 6, limits.maxY - label.height), limits.minY).rounded()))
        isHidden = !selection.intersects(visible)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.1, alpha: 0.8).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: NSPoint(x: 6, y: 2), withAttributes: Self.attributes)
    }
}

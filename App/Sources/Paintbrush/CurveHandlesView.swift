// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The points that make up an unfinished curve: squares for its ends, and circles for
/// its bends, joined to the ends they pull on. Never part of the image.
///
/// It lies above the zoomed canvas, so the points are the same size at every zoom level,
/// and can be seen when they are outside the image.
final class CurveHandlesView: NSView {
    struct Handles: Equatable {
        var start: CGPoint
        var end: CGPoint
        /// Empty until a bend is added.
        var bends: [CGPoint] = []
        /// Whether a single bend pulls on both ends.
        var hasSharedBend = false

        func map(_ transform: (CGPoint) -> CGPoint) -> Handles {
            Handles(start: transform(start), end: transform(end), bends: bends.map(transform),
                hasSharedBend: hasSharedBend)
        }
    }

    /// In this view's coordinates.
    var handles: Handles? {
        didSet {
            isHidden = handles == nil
            if handles != oldValue { needsDisplay = true }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        clipsToBounds = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let handles else { return }
        let arms = NSBezierPath()
        if let first = handles.bends.first, let last = handles.bends.last {
            arms.move(to: handles.start)
            arms.line(to: first)
            // A second bend that isn't placed yet has no arm.
            if handles.bends.count == 2 || handles.hasSharedBend {
                arms.move(to: handles.end)
                arms.line(to: last)
            }
        }
        // A light edge keeps the lines visible on any colour.
        NSColor.white.withAlphaComponent(0.9).setStroke()
        arms.lineWidth = 3
        arms.stroke()
        NSColor.controlAccentColor.setStroke()
        arms.lineWidth = 1
        arms.stroke()

        for point in [handles.start, handles.end] { mark(NSBezierPath(rect: Self.box(around: point)), .white) }
        for point in handles.bends {
            mark(NSBezierPath(ovalIn: Self.box(around: point)), .controlAccentColor)
        }
    }

    private static func box(around point: CGPoint) -> NSRect {
        NSRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
    }

    private func mark(_ path: NSBezierPath, _ fill: NSColor) {
        NSColor.white.setStroke()
        path.lineWidth = 4
        path.stroke()
        fill.setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

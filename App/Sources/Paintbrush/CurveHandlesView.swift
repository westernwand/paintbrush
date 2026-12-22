// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The points that make up an unfinished curve: squares for its ends, and circles for
/// its bends, joined to the ends they pull on. Never part of the image.
final class CurveHandlesView: GuideView {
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
        trace(arms)

        for point in [handles.start, handles.end] { markSquare(point) }
        for point in handles.bends { markCircle(point) }
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Points and lines for adjusting something that isn't finished.
///
/// It lies above the zoomed canvas, so the points are the same size at every zoom level,
/// and can be seen and grabbed when they are outside the image.
class GuideView: NSView {
    /// How close to a point a click has to be, on screen.
    static let reach: CGFloat = 8

    /// Gets the clicks on this view.
    private weak var canvas: NSView?

    init(canvas: NSView) {
        self.canvas = canvas
        super.init(frame: .zero)
        isHidden = true
        clipsToBounds = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !isHidden && frame.contains(point) ? canvas : nil
    }

    func trace(_ path: NSBezierPath) {
        // A light edge keeps the lines visible on any colour.
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 3
        path.stroke()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    func markSquare(_ point: CGPoint) { mark(NSBezierPath(rect: box(around: point)), .white) }
    func markCircle(_ point: CGPoint) { mark(NSBezierPath(ovalIn: box(around: point)), .controlAccentColor) }

    private func box(around point: CGPoint) -> NSRect {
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

/// The box around what Free Transform is changing, with a square to drag at each corner
/// and side.
final class TransformBoxView: GuideView {
    /// In this view's coordinates, going around the box.
    var corners: [CGPoint]? {
        didSet {
            isHidden = corners == nil
            if corners != oldValue { needsDisplay = true }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let corners, corners.count == 4 else { return }
        let outline = NSBezierPath()
        outline.move(to: corners[0])
        for corner in corners.dropFirst() { outline.line(to: corner) }
        outline.close()
        trace(outline)
        for i in 0..<4 {
            let next = corners[(i + 1) % 4]
            markSquare(CGPoint(x: (corners[i].x + next.x) / 2, y: (corners[i].y + next.y) / 2))
        }
        for corner in corners { markSquare(corner) }
    }
}

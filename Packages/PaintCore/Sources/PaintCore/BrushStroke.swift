// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// A freehand stroke with a round, hard-edged tip, for the pencil, brush and eraser.
///
/// The whole stroke is one coat of paint: a see-through colour doesn't get darker
/// where the stroke crosses itself.
public struct BrushStroke: Sendable {
    private let paint: Paint
    private let width: Int
    /// The bitmap before the stroke.
    private let original: Bitmap
    /// The stroke by itself.
    private var coat: Bitmap
    private var last: PixelPoint?

    /// Starts a stroke on a bitmap. Pass that same bitmap to `move`.
    public init(on bitmap: Bitmap, paint: Paint, width: Int) {
        self.paint = paint
        self.width = max(1, width)
        original = bitmap
        coat = Bitmap(size: bitmap.size)
    }

    /// Continues the stroke to a pixel, and returns the area that may have changed.
    /// The first call makes a dot.
    @discardableResult
    public mutating func move(to point: PixelPoint, on bitmap: inout Bitmap) -> PixelRect {
        precondition(bitmap.size == original.size, "The stroke was started on another bitmap")
        let start = last ?? point
        last = point
        guard paint.hasEffect else { return .empty }

        let offset = strokeOffset(width: width), reach = strokeReach(width: width)
        let from = CGPoint(x: CGFloat(start.x) + offset, y: CGFloat(start.y) + offset)
        let to = CGPoint(x: CGFloat(point.x) + offset, y: CGFloat(point.y) + offset)
        let area = PixelRect(
            covering: CGRect(
                x: min(from.x, to.x), y: min(from.y, to.y),
                width: abs(from.x - to.x), height: abs(from.y - to.y)
            ).insetBy(dx: -reach, dy: -reach)
        ).intersection(bitmap.bounds)
        guard !area.isEmpty else { return .empty }

        coat.draw { context in
            context.setShouldAntialias(false)
            context.setBlendMode(.copy)
            context.setStrokeColor(paint.cgColor)
            context.setLineWidth(CGFloat(width))
            context.setLineCap(.round)
            context.move(to: from)
            context.addLine(to: to)
            context.strokePath()
        }
        // Lay the coat over the original again, just where it grew.
        bitmap.copy(area, from: original)
        let coat = coat.makeImage()
        bitmap.draw { context in
            context.clip(to: CGRect(area))
            context.setBlendMode(paint.cgBlendMode)
            LayerTransform.identity.draw(coat, in: context)
        }
        return area
    }
}

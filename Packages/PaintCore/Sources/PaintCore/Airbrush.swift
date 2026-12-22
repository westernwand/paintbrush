// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// An airbrush that scatters single pixels in a circle. Call `spray` repeatedly
/// while the mouse button is down. The paint builds up over time.
public struct Airbrush: Hashable, Sendable {
    public var radius: Int
    /// How many pixels each call scatters. Some may land on the same spot.
    public var density: Int

    public init(radius: Int, density: Int) {
        self.radius = max(0, radius)
        self.density = max(1, density)
    }

    /// The original's spray for a line width. It expects 50 calls per second.
    public init(width: Int) {
        let width = min(max(1, width), 10_000)
        self.init(radius: 2 * width, density: width * width / 2)
    }

    /// Sprays once, and returns the area that may have changed.
    @discardableResult
    public func spray(
        _ paint: Paint, at center: PixelPoint, on bitmap: inout Bitmap,
        using random: inout some RandomNumberGenerator
    ) -> PixelRect {
        guard paint.hasEffect else { return .empty }
        var spots: Set<PixelPoint> = []
        var area = PixelRect.empty
        for _ in 0..<density {
            var dx: Int, dy: Int
            repeat {
                dx = .random(in: -radius...radius, using: &random)
                dy = .random(in: -radius...radius, using: &random)
            } while dx * dx + dy * dy > radius * radius
            let spot = PixelRect(x: center.x + dx, y: center.y + dy, width: 1, height: 1)
            guard !spot.intersection(bitmap.bounds).isEmpty else { continue }
            spots.insert(PixelPoint(x: spot.x, y: spot.y))
            area = area.union(spot)
        }
        guard !spots.isEmpty else { return .empty }
        bitmap.draw { context in
            context.setShouldAntialias(false)
            context.setBlendMode(paint.cgBlendMode)
            context.setFillColor(paint.cgColor)
            context.fill(spots.map { CGRect(x: $0.x, y: $0.y, width: 1, height: 1) })
        }
        return area
    }

    @discardableResult
    public func spray(_ paint: Paint, at center: PixelPoint, on bitmap: inout Bitmap) -> PixelRect {
        var random = SystemRandomNumberGenerator()
        return spray(paint, at: center, on: &bitmap, using: &random)
    }
}

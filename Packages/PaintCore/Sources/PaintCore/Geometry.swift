// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The position of one pixel. The origin is top-left and y grows downwards.
public struct PixelPoint: Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// The nearest point that makes a horizontal, vertical or 45° line from `start`,
    /// for drawing with Shift held down.
    public func snappedToLine(from start: PixelPoint) -> PixelPoint {
        let dx = x - start.x, dy = y - start.y
        let angle = atan2(Double(abs(dy)), Double(abs(dx))) * 180 / .pi
        if angle < 22.5 { return PixelPoint(x: x, y: start.y) }
        if angle > 67.5 { return PixelPoint(x: start.x, y: y) }
        return snappedToSquare(from: start)
    }

    /// The point that makes a square with `start` as the opposite corner, using the
    /// shorter side, for drawing with Shift held down.
    public func snappedToSquare(from start: PixelPoint) -> PixelPoint {
        let dx = x - start.x, dy = y - start.y
        let side = min(abs(dx), abs(dy))
        return PixelPoint(x: start.x + side * dx.signum(), y: start.y + side * dy.signum())
    }
}

/// A size in whole pixels.
public struct PixelSize: Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A rectangle of whole pixels. The origin is top-left and y grows downwards.
/// `maxX` and `maxY` are exclusive.
public struct PixelRect: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public static let empty = PixelRect(x: 0, y: 0, width: 0, height: 0)

    /// Negative sizes are treated as zero.
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public init(_ size: PixelSize) {
        self.init(x: 0, y: 0, width: size.width, height: size.height)
    }

    /// The rectangle with these two pixels in opposite corners.
    public init(from a: PixelPoint, to b: PixelPoint) {
        self.init(
            x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x) + 1, height: abs(a.y - b.y) + 1)
    }

    /// The smallest rectangle containing every pixel that `rect` touches.
    public init(covering rect: CGRect) {
        let whole = rect.integral
        self.init(x: Int(whole.minX), y: Int(whole.minY), width: Int(whole.width), height: Int(whole.height))
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var isEmpty: Bool { width == 0 || height == 0 }

    public func contains(_ point: PixelPoint) -> Bool {
        point.x >= x && point.x < maxX && point.y >= y && point.y < maxY
    }

    /// The overlap with another rectangle, or `.empty` if there is none.
    public func intersection(_ other: PixelRect) -> PixelRect {
        let left = max(x, other.x), top = max(y, other.y)
        let right = min(maxX, other.maxX), bottom = min(maxY, other.maxY)
        guard left < right, top < bottom else { return .empty }
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The smallest rectangle containing both. Empty rectangles are ignored.
    public func union(_ other: PixelRect) -> PixelRect {
        if isEmpty { return other }
        if other.isEmpty { return self }
        let left = min(x, other.x), top = min(y, other.y)
        return PixelRect(
            x: left, y: top,
            width: max(maxX, other.maxX) - left,
            height: max(maxY, other.maxY) - top)
    }
}

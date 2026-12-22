// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// A rectangular grid of pixels, stored row by row from the top left.
///
/// Bitmaps are values. Copies share storage until one of them is changed.
public struct Bitmap: Equatable, Sendable {
    public let size: PixelSize
    private var pixels: [Pixel]

    /// Creates a bitmap filled with one colour. Both dimensions must be positive.
    public init(size: PixelSize, fill: Pixel = .clear) {
        precondition(size.width > 0 && size.height > 0, "A bitmap can't be empty")
        self.size = size
        pixels = Array(repeating: fill, count: size.width * size.height)
    }

    public init(width: Int, height: Int, fill: Pixel = .clear) {
        self.init(size: PixelSize(width: width, height: height), fill: fill)
    }

    public var width: Int { size.width }
    public var height: Int { size.height }
    public var bounds: PixelRect { PixelRect(size) }
    var byteCount: Int { pixels.count * MemoryLayout<Pixel>.stride }

    /// The pixel at a position, which must be inside the bitmap.
    public subscript(x: Int, y: Int) -> Pixel {
        get { pixels[index(x, y)] }
        set { pixels[index(x, y)] = newValue }
    }

    /// Replaces the pixels in a rectangle, ignoring any part outside the bitmap.
    public mutating func fill(_ rect: PixelRect, with pixel: Pixel) {
        let area = rect.intersection(bounds)
        for y in area.y..<area.maxY {
            let start = y * width + area.x
            for i in start..<(start + area.width) { pixels[i] = pixel }
        }
    }

    /// Raw access in row-major order, for drawing and compositing loops.
    func withPixels<R>(_ body: (UnsafeBufferPointer<Pixel>) throws -> R) rethrows -> R {
        try pixels.withUnsafeBufferPointer(body)
    }

    mutating func withMutablePixels<R>(
        _ body: (UnsafeMutableBufferPointer<Pixel>) throws -> R
    ) rethrows -> R {
        try pixels.withUnsafeMutableBufferPointer { try body($0) }
    }

    private func index(_ x: Int, _ y: Int) -> Int {
        precondition(x >= 0 && x < width && y >= 0 && y < height, "Pixel is outside the bitmap")
        return y * width + x
    }
}

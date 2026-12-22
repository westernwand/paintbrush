// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// A rectangular grid of pixels, stored row by row from the top left.
///
/// Bitmaps are values. Copies share storage until one of them is changed, and
/// images made with `makeImage` share it in the same way.
public struct Bitmap: Equatable, Sendable {
    public let size: PixelSize
    private var storage: PixelStorage

    /// Creates a bitmap filled with one colour. Both dimensions must be positive.
    public init(size: PixelSize, fill: Pixel = .clear) {
        precondition(size.width > 0 && size.height > 0, "A bitmap can't be empty")
        self.size = size
        storage = PixelStorage(count: size.width * size.height, fill: fill)
    }

    public init(width: Int, height: Int, fill: Pixel = .clear) {
        self.init(size: PixelSize(width: width, height: height), fill: fill)
    }

    public var width: Int { size.width }
    public var height: Int { size.height }
    public var bounds: PixelRect { PixelRect(size) }
    var byteCount: Int { storage.byteCount }

    public static func == (a: Bitmap, b: Bitmap) -> Bool {
        a.size == b.size && a.storage.hasSamePixels(as: b.storage)
    }

    /// The pixel at a position, which must be inside the bitmap.
    public subscript(x: Int, y: Int) -> Pixel {
        get { withPixels { $0[index(x, y)] } }
        set {
            let i = index(x, y)
            withMutablePixels { $0[i] = newValue }
        }
    }

    /// Replaces the pixels in a rectangle, ignoring any part outside the bitmap.
    public mutating func fill(_ rect: PixelRect, with pixel: Pixel) {
        let area = rect.intersection(bounds), width = width
        withMutablePixels { pixels in
            for y in area.y..<area.maxY {
                let start = y * width + area.x
                pixels[start..<(start + area.width)].update(repeating: pixel)
            }
        }
    }

    /// Part of the bitmap as a new one. Nil if the area is outside the bitmap.
    public func cropped(to area: PixelRect) -> Bitmap? {
        makeImage(of: area).map(Bitmap.init)
    }

    /// The smallest rectangle around every pixel that isn't fully transparent, or nil if
    /// there are none.
    public var visibleBounds: PixelRect? {
        guard let patch = BitmapPatch(from: Bitmap(size: size), to: self) else { return nil }
        return patch.bounds
    }

    /// Draws another bitmap with its top-left corner at a position, and returns the
    /// area it covered.
    @discardableResult
    public mutating func stamp(_ other: Bitmap, at origin: PixelPoint) -> PixelRect {
        let area = PixelRect(x: origin.x, y: origin.y, width: other.width, height: other.height)
            .intersection(bounds)
        guard !area.isEmpty else { return .empty }
        let image = other.makeImage()
        draw { LayerTransform(x: Double(origin.x), y: Double(origin.y)).draw(image, in: $0) }
        return area
    }

    /// A copy in which every pixel of exactly this colour is transparent.
    public func removing(_ color: Pixel) -> Bitmap {
        var result = self
        result.withMutablePixels { pixels in
            for i in pixels.indices where pixels[i] == color { pixels[i] = .clear }
        }
        return result
    }

    /// Copies the pixels in a rectangle from the same place in a bitmap of the same size.
    public mutating func copy(_ rect: PixelRect, from other: Bitmap) {
        precondition(size == other.size, "The bitmaps must be the same size")
        let area = rect.intersection(bounds), width = width
        other.withPixels { source in
            withMutablePixels { target in
                for y in area.y..<area.maxY {
                    let row = (y * width + area.x)..<(y * width + area.maxX)
                    _ = target[row].update(fromContentsOf: source[row])
                }
            }
        }
    }

    // MARK: Core Graphics

    /// Draws into the bitmap with Core Graphics. The origin is the top-left corner
    /// and y grows downwards. Don't keep the context after `body` returns.
    public mutating func draw<R>(_ body: (CGContext) throws -> R) rethrows -> R {
        let size = size
        return try withMutablePixels { pixels in
            try body(Self.context(pixels.baseAddress!, size: size))
        }
    }

    /// Splits an area into horizontal strips and draws them at the same time on several
    /// cores. `body` is called once for each strip, and must only draw inside it.
    mutating func drawConcurrently(
        _ area: PixelRect, strips: Int, _ body: @Sendable (CGContext, PixelRect) -> Void
    ) {
        let area = area.intersection(bounds), width = width
        guard !area.isEmpty else { return }
        let strips = min(max(strips, 1), area.height)
        withMutablePixels { pixels in
            // Each strip has its own rows, so no two threads touch the same pixels.
            nonisolated(unsafe) let start = pixels.baseAddress!
            DispatchQueue.concurrentPerform(iterations: strips) { i in
                let top = area.y + area.height * i / strips
                let bottom = area.y + area.height * (i + 1) / strips
                let context = Self.context(
                    start + top * width, size: PixelSize(width: width, height: bottom - top))
                context.translateBy(x: 0, y: -CGFloat(top))
                body(context, PixelRect(x: area.x, y: top, width: area.width, height: bottom - top))
            }
        }
    }

    /// A context that draws into rows of pixels, with a top-left origin.
    private static func context(_ pixels: UnsafeMutablePointer<Pixel>, size: PixelSize) -> CGContext {
        let context = CGContext(
            data: pixels, width: size.width, height: size.height,
            bitsPerComponent: 8, bytesPerRow: size.width * MemoryLayout<Pixel>.stride,
            space: colorSpace, bitmapInfo: bitmapInfo.rawValue)!
        context.translateBy(x: 0, y: CGFloat(size.height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    /// The bitmap as an image. The pixels are shared, not copied.
    public func makeImage() -> CGImage {
        makeImage(alpha: .premultipliedLast)
    }

    /// Part of the bitmap as an image with its own copy of the pixels. Nil if the area is
    /// outside the bitmap.
    ///
    /// Use this for the screen. macOS can hold on to what a view draws, and with a
    /// shared image, the next change would have to copy the whole bitmap.
    public func makeImage(of area: PixelRect) -> CGImage? {
        let area = area.intersection(bounds)
        guard !area.isEmpty else { return nil }
        var part = Bitmap(width: area.width, height: area.height)
        let width = width
        withPixels { source in
            part.withMutablePixels { target in
                for y in 0..<area.height {
                    let start = (area.y + y) * width + area.x
                    _ = target[(y * area.width)..<((y + 1) * area.width)]
                        .update(fromContentsOf: source[start..<(start + area.width)])
                }
            }
        }
        return part.makeImage()
    }

    /// Pass `.noneSkipLast` only if every pixel is solid.
    func makeImage(alpha: CGImageAlphaInfo) -> CGImage {
        // The image keeps the storage alive, and that extra reference makes the
        // bitmap copy its pixels if it is changed while the image still exists.
        let provider = CGDataProvider(
            dataInfo: Unmanaged.passRetained(storage).toOpaque(),
            data: storage.pixels.baseAddress!, size: storage.byteCount,
            releaseData: { info, _, _ in Unmanaged<PixelStorage>.fromOpaque(info!).release() })!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * MemoryLayout<Pixel>.stride, space: Self.colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)!
    }

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

    // MARK: Raw access

    /// The pixels in row-major order.
    func withPixels<R>(_ body: (UnsafeBufferPointer<Pixel>) throws -> R) rethrows -> R {
        try withExtendedLifetime(storage) { try body(UnsafeBufferPointer(storage.pixels)) }
    }

    mutating func withMutablePixels<R>(
        _ body: (UnsafeMutableBufferPointer<Pixel>) throws -> R
    ) rethrows -> R {
        if !isKnownUniquelyReferenced(&storage) { storage = PixelStorage(copying: storage) }
        return try withExtendedLifetime(storage) { try body(storage.pixels) }
    }

    private func index(_ x: Int, _ y: Int) -> Int {
        precondition(x >= 0 && x < width && y >= 0 && y < height, "Pixel is outside the bitmap")
        return y * width + x
    }
}

/// The memory behind a bitmap.
///
/// Safe to share between threads because it is only written to while a single
/// bitmap refers to it.
private final class PixelStorage: @unchecked Sendable {
    let pixels: UnsafeMutableBufferPointer<Pixel>

    init(count: Int, fill: Pixel) {
        pixels = .allocate(capacity: count)
        pixels.initialize(repeating: fill)
    }

    init(copying other: PixelStorage) {
        pixels = .allocate(capacity: other.pixels.count)
        _ = pixels.initialize(fromContentsOf: other.pixels)
    }

    deinit { pixels.deallocate() }

    var byteCount: Int { pixels.count * MemoryLayout<Pixel>.stride }

    func hasSamePixels(as other: PixelStorage) -> Bool {
        self === other
            || (byteCount == other.byteCount
                && memcmp(pixels.baseAddress!, other.pixels.baseAddress!, byteCount) == 0)
    }
}

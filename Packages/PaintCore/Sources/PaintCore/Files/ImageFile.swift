// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A flat image format that the app can open and export.
public enum ImageFormat: String, CaseIterable, Sendable {
    case png, jpeg, tiff, bmp, gif, heic

    public var type: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .tiff: .tiff
        case .bmp: .bmp
        case .gif: .gif
        case .heic: .heic
        }
    }

    /// Whether transparency survives. In GIF, each pixel is either solid or clear.
    public var supportsAlpha: Bool { self != .jpeg && self != .bmp }

    /// Whether a quality setting makes a difference.
    public var isLossy: Bool { self == .jpeg || self == .heic }
}

/// Reads and writes flat images.
public enum ImageFile {
    /// Encodes a bitmap.
    ///
    /// - Parameters:
    ///   - quality: From 0 to 1, for lossy formats.
    ///   - background: The colour behind see-through pixels in formats without
    ///     transparency. Pass one for other formats to remove their transparency too.
    public static func encode(
        _ bitmap: Bitmap, as format: ImageFormat, quality: Double = 0.9, background: Pixel? = nil
    ) throws -> Data {
        var image: CGImage
        if !format.supportsAlpha || background != nil {
            var solid = Bitmap(size: bitmap.size, fill: background ?? .white)
            solid.draw { LayerTransform.identity.draw(bitmap.makeImage(), in: $0) }
            image = solid.makeImage(alpha: .noneSkipLast)
        } else if format == .png || format == .tiff {
            image = bitmap.makeStraightImage()
        } else {
            image = bitmap.makeImage()
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, format.type.identifier as CFString, 1, nil)
        else { throw FileError.cannotEncode }
        var options: [CFString: Any] = [:]
        if format.isLossy {
            options[kCGImageDestinationLossyCompressionQuality] = min(max(quality, 0), 1)
        }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FileError.cannotEncode }
        return data as Data
    }

    /// Decodes any image that macOS can read, converted to sRGB and turned upright.
    /// Only the first frame of an animation is used.
    public static func decode(_ data: Data) throws -> Bitmap {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            CGImageSourceGetCount(source) > 0,
            let info = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            let width = info[kCGImagePropertyPixelWidth] as? Int,
            let height = info[kCGImagePropertyPixelHeight] as? Int
        else { throw FileError.wrongFormat }
        guard PixelSize(width: width, height: height).isSupported else { throw FileError.tooLarge }

        let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
        let image: CGImage?
        if orientation == 1 {
            image = CGImageSourceCreateImageAtIndex(source, 0, options)
        } else {
            // At full size, this "thumbnail" is the image itself, turned upright.
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            ] as CFDictionary)
        }
        guard let image else { throw FileError.damaged("the image") }
        guard PixelSize(width: image.width, height: image.height).isSupported else { throw FileError.tooLarge }
        return Bitmap(image)
    }
}

extension PaintDocument {
    /// A document made from a flat image.
    public init(image: Bitmap) {
        self.init(size: image.size, layers: [Layer(name: "Background", content: .raster(image))])!
    }
}

extension Bitmap {
    /// The pixels of an image, converted to sRGB.
    init(_ image: CGImage) {
        if let exact = Bitmap(straight: image) {
            self = exact
            return
        }
        self.init(width: image.width, height: image.height)
        draw { context in
            context.setBlendMode(.copy)
            LayerTransform.identity.draw(image, in: context)
        }
    }

    /// An image with ordinary (not premultiplied) colours, which is how PNG stores
    /// them. Converting here, with exact rounding, means that saving and reopening
    /// gives back identical pixels.
    func makeStraightImage() -> CGImage {
        var data = Data(count: byteCount)
        data.withUnsafeMutableBytes { bytes in
            withPixels { pixels in
                for (i, pixel) in pixels.enumerated() {
                    let c = pixel.a == 255 ? (pixel.r, pixel.g, pixel.b, 255) : pixel.components
                    bytes[i * 4] = c.0
                    bytes[i * 4 + 1] = c.1
                    bytes[i * 4 + 2] = c.2
                    bytes[i * 4 + 3] = c.3
                }
            }
        }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: Self.colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: CGDataProvider(data: data as CFData)!, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)!
    }

    /// Reads an image laid out like the ones from `makeStraightImage`, or returns nil.
    private init?(straight image: CGImage) {
        guard image.alphaInfo == .last, image.byteOrderInfo == .orderDefault,
            !image.bitmapInfo.contains(.floatComponents),
            image.bitsPerComponent == 8, image.bitsPerPixel == 32,
            image.colorSpace?.name == CGColorSpace.sRGB, image.decode == nil,
            let data = image.dataProvider?.data as Data?,
            data.count >= image.bytesPerRow * (image.height - 1) + image.width * 4
        else { return nil }
        self.init(width: image.width, height: image.height)
        let width = width, height = height, bytesPerRow = image.bytesPerRow
        withMutablePixels { pixels in
            data.withUnsafeBytes { bytes in
                for y in 0..<height {
                    for x in 0..<width {
                        let i = y * bytesPerRow + x * 4
                        pixels[y * width + x] = Pixel(
                            red: bytes[i], green: bytes[i + 1], blue: bytes[i + 2], alpha: bytes[i + 3])
                    }
                }
            }
        }
    }
}

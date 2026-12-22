// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A change of direction that moves every pixel without blending any.
public enum Turn: CaseIterable, Sendable {
    case flipHorizontal, flipVertical
    /// A quarter turn clockwise.
    case right
    /// A quarter turn counterclockwise.
    case left

    var isQuarter: Bool { self == .right || self == .left }
}

/// Changes to the whole image. They include hidden and locked layers, because the layers
/// have to keep fitting together.
extension PaintDocument {
    /// Changes the size of the canvas without scaling anything. `offset` is where the old
    /// canvas's top-left corner ends up. Pixels that are left outside are kept in their
    /// layers. New space is transparent, or filled on the lowest layer.
    public mutating func resizeCanvas(
        to newSize: PixelSize, offset: PixelPoint = PixelPoint(x: 0, y: 0), fill: Pixel = .clear
    ) {
        let old = PixelRect(x: offset.x, y: offset.y, width: size.width, height: size.height)
        replace(size: newSize) { index, layer in
            var layer = layer
            layer.transform = layer.transform.moved(x: Double(offset.x), y: Double(offset.y))
            layer = layer.covering(newSize)
            guard index == 0, fill != .clear else { return layer }

            // Behind the layer's own pixels, and not where the old canvas was.
            let origin = layer.canvasBounds
            var pixels = Bitmap(size: layer.bitmap.size)
            pixels.fill(PixelRect(x: -origin.x, y: -origin.y, width: newSize.width, height: newSize.height), with: fill)
            pixels.fill(
                PixelRect(x: old.x - origin.x, y: old.y - origin.y, width: old.width, height: old.height)
                    .intersection(pixels.bounds),
                with: .clear)
            pixels.stamp(layer.bitmap, at: PixelPoint(x: 0, y: 0))
            layer.content = .raster(pixels)
            return layer
        }
    }

    /// Cuts the image down to part of the canvas. Everything outside is discarded.
    /// Returns false if the area is empty or already the whole canvas.
    @discardableResult
    public mutating func crop(to area: PixelRect) -> Bool {
        let area = area.intersection(bounds)
        guard !area.isEmpty, area != bounds else { return false }
        let newSize = PixelSize(width: area.width, height: area.height)
        replace(size: newSize) { _, layer in
            var pixels = Bitmap(size: newSize)
            pixels.stamp(layer.bitmap, with: layer.transform.moved(x: -Double(area.x), y: -Double(area.y)))
            var layer = layer
            layer.content = .raster(pixels)
            layer.transform = .identity
            return layer
        }
        return true
    }

    /// Scales the whole image.
    public mutating func resizeImage(to newSize: PixelSize, resampling: Resampling) {
        guard newSize != size else { return }
        let scaleX = Double(newSize.width) / Double(size.width)
        let scaleY = Double(newSize.height) / Double(size.height)
        let oldSize = size
        replace(size: newSize) { _, layer in
            var layer = layer.covering(oldSize)
            let area = layer.canvasBounds
            let width = Double(area.width), height = Double(area.height)
            layer.transform = LayerTransform(
                x: (Double(area.x) + width / 2) * scaleX - width / 2,
                y: (Double(area.y) + height / 2) * scaleY - height / 2,
                scaleX: scaleX, scaleY: scaleY, resampling: resampling)
            return layer.covering(newSize)
        }
    }

    /// Flips or turns the whole image.
    public mutating func turn(_ turn: Turn) {
        let old = size
        let newSize = turn.isQuarter ? PixelSize(width: old.height, height: old.width) : old
        replace(size: newSize) { _, layer in
            var layer = layer.covering(old)
            let area = layer.canvasBounds
            let (x, y) = switch turn {
            case .flipHorizontal: (old.width - area.maxX, area.y)
            case .flipVertical: (area.x, old.height - area.maxY)
            case .right: (old.height - area.maxY, area.x)
            case .left: (area.y, old.width - area.maxX)
            }
            layer.content = .raster(layer.bitmap.turned(turn))
            layer.transform = LayerTransform(x: Double(x), y: Double(y))
            return layer
        }
    }

    /// Replaces the size and every layer, keeping their identities and the active layer.
    private mutating func replace(size newSize: PixelSize, _ change: (Int, Layer) -> Layer) {
        let active = activeLayerID
        let changed = layers.enumerated().map { change($0.offset, $0.element) }
        self = PaintDocument(size: newSize, layers: changed)!
        activate(active)
    }
}

extension Bitmap {
    /// A copy that is flipped or turned.
    public func turned(_ turn: Turn) -> Bitmap {
        var transform = LayerTransform()
        var result = self
        switch turn {
        case .flipHorizontal: transform.scaleX = -1
        case .flipVertical: transform.scaleY = -1
        case .right, .left:
            result = Bitmap(width: height, height: width)
            transform.rotation = turn == .right ? .pi / 2 : -.pi / 2
            transform.x = Double(height - width) / 2
            transform.y = Double(width - height) / 2
        }
        result.fill(result.bounds, with: .clear)
        result.stamp(self, with: transform)
        return result
    }

    /// Turns every colour in an area into its opposite. Transparency stays the same.
    public mutating func invertColors(in area: PixelRect) {
        let area = area.intersection(bounds)
        let rowLength = width
        withMutablePixels { pixels in
            for y in area.y..<area.maxY {
                for i in (y * rowLength + area.x)..<(y * rowLength + area.maxX) {
                    // Colours are stored multiplied by alpha, so alpha is their "white".
                    let p = pixels[i]
                    pixels[i] = Pixel(
                        premultipliedRed: p.a - min(p.r, p.a), green: p.a - min(p.g, p.a),
                        blue: p.a - min(p.b, p.a), alpha: p.a)
                }
            }
        }
    }
}

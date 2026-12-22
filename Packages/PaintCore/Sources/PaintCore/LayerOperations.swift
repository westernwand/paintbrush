// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

extension Layer {
    /// The layer with pixels that cover at least the whole canvas, and nothing but a
    /// whole-pixel offset as its transform, so that tools can draw anywhere on it.
    /// Pixels outside the canvas are kept. The layer looks the same as before.
    public func covering(_ canvas: PixelSize) -> Layer {
        let canvasArea = PixelRect(canvas)
        if transform.wholePixelOffset != nil && canvasBounds.union(canvasArea) == canvasBounds { return self }

        var area = canvasArea
        if let visible = bitmap.visibleBounds {
            area = area.union(transform.canvasBounds(of: bitmap.size, portion: visible))
        }
        if !PixelSize(width: area.width, height: area.height).isSupported { area = canvasArea }

        var pixels = Bitmap(width: area.width, height: area.height)
        pixels.stamp(bitmap, with: transform.moved(x: -Double(area.x), y: -Double(area.y)))
        var result = self
        result.content = .raster(pixels)
        result.transform = LayerTransform(x: Double(area.x), y: Double(area.y))
        return result
    }

    /// A small picture of the layer on its canvas, at most `side` pixels wide and high.
    public func thumbnail(canvas: PixelSize, side: Int) -> CGImage {
        let scale = min(Double(side) / Double(max(canvas.width, canvas.height)), 1)
        var result = Bitmap(
            width: max(Int((Double(canvas.width) * scale).rounded()), 1),
            height: max(Int((Double(canvas.height) * scale).rounded()), 1))
        var smooth = transform
        smooth.resampling = .smooth
        result.draw { context in
            context.scaleBy(x: scale, y: scale)
            smooth.draw(bitmap.makeImage(), in: context)
        }
        return result.makeImage()
    }
}

extension LayerTransform {
    public func moved(x dx: Double, y dy: Double) -> LayerTransform {
        var result = self
        result.x += dx
        result.y += dy
        return result
    }

    /// Where the corners of a layer of the given size are on the canvas, going around it
    /// from its top left.
    public func corners(of size: PixelSize) -> [CGPoint] {
        [(0, 0), (size.width, 0), (size.width, size.height), (0, size.height)].map {
            canvasPoint(at: CGPoint(x: $0.0, y: $0.1), size: size)
        }
    }

    /// The smallest whole-pixel area around a layer of the given size.
    public func box(of size: PixelSize) -> PixelRect {
        let corners = corners(of: size)
        let x = corners.map(\.x), y = corners.map(\.y)
        // Ignore rounding noise, which would add a row of empty pixels.
        let noise = 1e-6
        return PixelRect(covering: CGRect(
            x: x.min()! + noise, y: y.min()! + noise,
            width: x.max()! - x.min()! - 2 * noise, height: y.max()! - y.min()! - 2 * noise))
    }

    /// Whether the sides are parallel to the canvas's.
    public var isUpright: Bool {
        abs(sin(rotation)) < 1e-9 || abs(cos(rotation)) < 1e-9
    }

    /// If the layer is upright, gives it a whole-pixel size and position, so that its
    /// pixels line up with the canvas's.
    public func aligned(for size: PixelSize) -> LayerTransform {
        guard isUpright else { return self }
        var result = self
        let width = max((Double(size.width) * abs(scaleX)).rounded(), 1)
        let height = max((Double(size.height) * abs(scaleY)).rounded(), 1)
        result.scaleX = (scaleX < 0 ? -width : width) / Double(size.width)
        result.scaleY = (scaleY < 0 ? -height : height) / Double(size.height)
        let isOnItsSide = abs(cos(rotation)) < 1e-9
        let across = isOnItsSide ? height : width, down = isOnItsSide ? width : height
        let centerX = x + Double(size.width) / 2, centerY = y + Double(size.height) / 2
        result.x = (centerX - across / 2).rounded() + across / 2 - Double(size.width) / 2
        result.y = (centerY - down / 2).rounded() + down / 2 - Double(size.height) / 2
        // Nothing to blend when every pixel lands exactly on another.
        if abs(result.scaleX) == 1 && abs(result.scaleY) == 1 { result.resampling = .nearest }
        return result
    }
}

extension Bitmap {
    /// Draws another bitmap, transformed as a layer would be on a canvas the size of this
    /// bitmap. Returns the area that may have changed.
    @discardableResult
    public mutating func stamp(_ other: Bitmap, with transform: LayerTransform) -> PixelRect {
        let area = transform.canvasBounds(of: other.size).intersection(bounds)
        guard !area.isEmpty else { return .empty }
        let image = other.makeImage()
        draw { transform.draw(image, in: $0) }
        return area
    }
}

extension PaintDocument {
    /// A name such as "Layer 2" that no layer has yet.
    public var nextLayerName: String {
        let names = Set(layers.map(\.name))
        var number = layers.count
        while true {
            let name = "Layer \(number)"
            if !names.contains(name) { return name }
            number += 1
        }
    }

    /// Merging needs a layer below, and both have to be visible and unlocked.
    public func canMergeDown(_ id: Layer.ID) -> Bool {
        guard let i = index(of: id), i > 0 else { return false }
        return layers[i - 1...i].allSatisfy { $0.isVisible && !$0.isLocked }
    }

    /// Merges a layer into the one below it, which keeps its name and blend mode.
    /// Returns false if that isn't possible.
    @discardableResult
    public mutating func mergeDown(_ id: Layer.ID) -> Bool {
        guard canMergeDown(id), let i = index(of: id) else { return false }
        // The lower layer's opacity becomes part of its pixels. Its blend mode is for the
        // layers below, so it is kept for later.
        var lower = layers[i - 1]
        lower.blendMode = .normal
        merge([lower, layers[i]], into: layers[i - 1], blendMode: layers[i - 1].blendMode)
        return true
    }

    public var canMergeVisible: Bool {
        let visible = layers.filter(\.isVisible)
        return visible.count > 1 && !visible.contains(where: \.isLocked)
    }

    /// Merges all visible layers into the lowest of them. Hidden layers are left alone.
    @discardableResult
    public mutating func mergeVisible() -> Bool {
        guard canMergeVisible else { return false }
        let visible = layers.filter(\.isVisible)
        merge(visible, into: visible[0], blendMode: .normal)
        return true
    }

    public var canFlatten: Bool {
        layers.count > 1 && !layers.contains(where: \.isLocked)
    }

    /// Replaces all layers with one that looks the same. Hidden layers are discarded.
    @discardableResult
    public mutating func flatten() -> Bool {
        guard canFlatten else { return false }
        let result = Layer(name: layers[0].name, content: .raster(Compositor.flatten(self)))
        self = PaintDocument(size: size, layers: [result])!
        return true
    }

    /// Replaces layers with one that has the identity and place of `target`.
    private mutating func merge(_ merged: [Layer], into target: Layer, blendMode: BlendMode) {
        var area = bounds
        for layer in merged {
            guard let visible = layer.bitmap.visibleBounds else { continue }
            area = area.union(layer.transform.canvasBounds(of: layer.bitmap.size, portion: visible))
        }
        if !PixelSize(width: area.width, height: area.height).isSupported { area = bounds }

        var pixels = Bitmap(width: area.width, height: area.height)
        pixels.draw { context in
            context.translateBy(x: -CGFloat(area.x), y: -CGFloat(area.y))
            Compositor.draw(merged, in: context, area: area)
        }
        activate(target.id)
        for layer in merged where layer.id != target.id { remove(layer.id) }
        update(target.id) {
            $0.content = .raster(pixels)
            $0.transform = LayerTransform(x: Double(area.x), y: Double(area.y))
            $0.opacity = 1
            $0.blendMode = blendMode
        }
    }
}

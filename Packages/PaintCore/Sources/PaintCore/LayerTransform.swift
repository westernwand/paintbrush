// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// How a scaled or rotated layer picks its colours.
public enum Resampling: String, CaseIterable, Sendable {
    /// Hard-edged pixels.
    case nearest
    /// Blending between neighbouring pixels.
    case smooth
}

/// Where a layer sits on the canvas.
///
/// The layer is scaled, then rotated, both around its own centre, and then moved.
/// The layer's pixels aren't changed, so a transform can be adjusted without loss.
public struct LayerTransform: Hashable, Sendable {
    /// Offset of the untransformed layer's top-left corner from the canvas's.
    public var x: Double
    public var y: Double
    /// Negative values flip the layer.
    public var scaleX: Double
    public var scaleY: Double
    /// Radians, clockwise on screen.
    public var rotation: Double
    public var resampling: Resampling

    public static let identity = LayerTransform()

    public init(
        x: Double = 0, y: Double = 0,
        scaleX: Double = 1, scaleY: Double = 1,
        rotation: Double = 0,
        resampling: Resampling = .nearest
    ) {
        self.x = x
        self.y = y
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.rotation = rotation
        self.resampling = resampling
    }

    /// The whole-pixel offset, if this transform does nothing but move by one.
    var wholePixelOffset: (x: Int, y: Int)? {
        guard scaleX == 1, scaleY == 1, rotation == 0,
            let x = Int(exactly: x), let y = Int(exactly: y),
            abs(x) <= Self.limit, abs(y) <= Self.limit
        else { return nil }
        return (x, y)
    }

    /// False when the layer is squashed to nothing or a value isn't a usable number.
    private var isDrawable: Bool {
        [x, y, scaleX, scaleY, rotation].allSatisfy(\.isFinite) && scaleX != 0 && scaleY != 0
            && (1 / scaleX).isFinite && (1 / scaleY).isFinite
    }

    /// Sine and cosine, with rounding noise removed so quarter turns are exact.
    private var sineAndCosine: (sin: Double, cos: Double) {
        func snap(_ v: Double) -> Double { abs(v) < 1e-12 ? 0 : v }
        return (snap(sin(rotation)), snap(cos(rotation)))
    }

    /// The canvas area that a layer of the given size can touch.
    func canvasBounds(of size: PixelSize) -> PixelRect {
        canvasBounds(of: size, portion: PixelRect(size))
    }

    /// The canvas area that part of a layer can touch. `portion` is in layer pixels.
    func canvasBounds(of size: PixelSize, portion: PixelRect) -> PixelRect {
        if portion.isEmpty { return .empty }
        if let offset = wholePixelOffset {
            return PixelRect(
                x: portion.x + offset.x, y: portion.y + offset.y,
                width: portion.width, height: portion.height)
        }
        guard isDrawable else { return .empty }
        let (sin, cos) = sineAndCosine
        // Smooth scaling spreads each pixel over its neighbours.
        let margin = resampling == .smooth ? 4.0 : 0
        let halfW = (Double(portion.width) / 2 + margin) * abs(scaleX)
        let halfH = (Double(portion.height) / 2 + margin) * abs(scaleY)
        let reachX = halfW * abs(cos) + halfH * abs(sin) + 1
        let reachY = halfW * abs(sin) + halfH * abs(cos) + 1
        // The portion's centre, measured from the layer's centre and then transformed.
        let fromCentreX = (Double(portion.x) + Double(portion.width - size.width) / 2) * scaleX
        let fromCentreY = (Double(portion.y) + Double(portion.height - size.height) / 2) * scaleY
        let centreX = x + Double(size.width) / 2 + fromCentreX * cos - fromCentreY * sin
        let centreY = y + Double(size.height) / 2 + fromCentreX * sin + fromCentreY * cos

        func whole(_ v: Double) -> Int { Int(min(max(v, -Double(Self.limit)), Double(Self.limit))) }
        let left = whole((centreX - reachX).rounded(.down))
        let top = whole((centreY - reachY).rounded(.down))
        return PixelRect(
            x: left, y: top,
            width: whole((centreX + reachX).rounded(.up)) - left,
            height: whole((centreY + reachY).rounded(.up)) - top)
    }

    /// Where a position on a layer of the given size is on the canvas.
    func canvasPoint(at point: CGPoint, size: PixelSize) -> CGPoint {
        let (sin, cos) = sineAndCosine
        let halfWidth = Double(size.width) / 2, halfHeight = Double(size.height) / 2
        let dx = (point.x - halfWidth) * scaleX, dy = (point.y - halfHeight) * scaleY
        return CGPoint(x: x + halfWidth + dx * cos - dy * sin, y: y + halfHeight + dx * sin + dy * cos)
    }

    /// The pixel of a layer of the given size that is under a canvas position.
    func layerPixel(at point: CGPoint, size: PixelSize) -> PixelPoint? {
        guard isDrawable else { return nil }
        let (sin, cos) = sineAndCosine
        let halfWidth = Double(size.width) / 2, halfHeight = Double(size.height) / 2
        let dx = point.x - x - halfWidth, dy = point.y - y - halfHeight
        let layerX = (dx * cos + dy * sin) / scaleX + halfWidth
        let layerY = (dy * cos - dx * sin) / scaleY + halfHeight
        // Beyond this, drawing would be meaningless and could overflow.
        guard abs(layerX) < 1e6, abs(layerY) < 1e6 else { return nil }
        return PixelPoint(x: Int(layerX.rounded(.down)), y: Int(layerY.rounded(.down)))
    }

    /// Draws a layer's image where this transform puts it. The context's origin must
    /// be the canvas's top-left corner, with y growing downwards.
    func draw(_ image: CGImage, in context: CGContext) {
        guard isDrawable else { return }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let (sin, cos) = sineAndCosine
        context.setShouldAntialias(resampling == .smooth)
        context.interpolationQuality = resampling == .smooth ? .high : .none
        context.translateBy(x: x + width / 2, y: y + height / 2)
        context.concatenate(CGAffineTransform(a: cos, b: sin, c: -sin, d: cos, tx: 0, ty: 0))
        // Core Graphics draws images bottom-up, so flip y to keep them upright.
        context.scaleBy(x: scaleX, y: -scaleY)
        context.draw(image, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
    }

    /// Far beyond any real canvas, and small enough that sums can't overflow.
    private static let limit = 1 << 40
}

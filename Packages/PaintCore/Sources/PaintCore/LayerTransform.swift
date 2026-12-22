// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How a scaled or rotated layer picks its colours.
public enum Resampling: String, CaseIterable, Sendable {
    /// Hard-edged pixels.
    case nearest
    /// Bilinear blending between neighbouring pixels.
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
        // Smooth edges fade out over half a layer pixel beyond the layer.
        let margin = resampling == .smooth ? 0.5 : 0
        let halfW = (Double(portion.width) / 2 + margin) * abs(scaleX)
        let halfH = (Double(portion.height) / 2 + margin) * abs(scaleY)
        let reachX = halfW * abs(cos) + halfH * abs(sin)
        let reachY = halfW * abs(sin) + halfH * abs(cos)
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

    /// Maps canvas positions back to layer positions. Nil if nothing can be drawn.
    func canvasToLayer(size: PixelSize) -> InverseMap? {
        guard isDrawable else { return nil }
        let (sin, cos) = sineAndCosine
        let halfW = Double(size.width) / 2, halfH = Double(size.height) / 2
        let centreX = x + halfW, centreY = y + halfH
        let a = cos / scaleX, b = sin / scaleX
        let c = -sin / scaleY, d = cos / scaleY
        return InverseMap(
            a: a, b: b, c: c, d: d,
            tx: halfW - a * centreX - b * centreY,
            ty: halfH - c * centreX - d * centreY)
    }

    /// Far beyond any real canvas, and small enough that sums can't overflow.
    private static let limit = 1 << 40
}

/// An affine map: `(a·x + b·y + tx, c·x + d·y + ty)`.
struct InverseMap {
    var a, b, c, d, tx, ty: Double
}

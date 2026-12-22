// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing
@testable import PaintCore

private let red = Pixel(red: 255, green: 0, blue: 0)
private let green = Pixel(red: 0, green: 255, blue: 0)
private let blue = Pixel(red: 0, green: 0, blue: 255)

private func raster(_ bitmap: Bitmap, _ transform: LayerTransform = .identity) -> Layer {
    Layer(name: "Layer", content: .raster(bitmap), transform: transform)
}

/// Every pixel different, some of them see-through.
private func noise(width: Int, height: Int, seed: UInt64) -> Bitmap {
    var state = seed
    func next() -> UInt8 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return UInt8(state >> 56)
    }
    var bitmap = Bitmap(width: width, height: height)
    for y in 0..<height {
        for x in 0..<width {
            bitmap[x, y] = Pixel(red: next(), green: next(), blue: next(), alpha: next())
        }
    }
    return bitmap
}

/// Flattens one layer on a clear canvas.
private func render(_ layer: Layer, width: Int, height: Int) -> Bitmap {
    Compositor.flatten(PaintDocument(size: PixelSize(width: width, height: height), layers: [layer])!)
}

private func rows(_ bitmap: Bitmap) -> [[Pixel]] {
    (0..<bitmap.height).map { y in (0..<bitmap.width).map { bitmap[$0, y] } }
}

@Test func emptyAreasStayTransparent() {
    let doc = PaintDocument(size: PixelSize(width: 2, height: 2), background: .clear)
    #expect(Compositor.flatten(doc) == Bitmap(width: 2, height: 2))
}

@Test func layerOrderVisibilityAndOpacity() {
    var doc = PaintDocument(size: PixelSize(width: 1, height: 1))
    doc.add(raster(Bitmap(width: 1, height: 1, fill: .black)))
    let top = doc.activeLayerID
    #expect(Compositor.flatten(doc)[0, 0] == .black)
    doc.update(top) { $0.opacity = 0.2 }
    #expect(Compositor.flatten(doc)[0, 0] == Pixel(red: 204, green: 204, blue: 204))
    doc.update(top) { $0.isVisible = false }
    #expect(Compositor.flatten(doc)[0, 0] == .white)
    doc.update(top) { $0.isVisible = true; $0.opacity = 1 }
    doc.move(top, to: 0)
    #expect(Compositor.flatten(doc)[0, 0] == .white)
}

@Test func layersAreClippedToTheCanvas() {
    let bitmap = noise(width: 3, height: 3, seed: 1)
    let result = render(raster(bitmap, LayerTransform(x: -1, y: 1)), width: 3, height: 3)
    #expect(result[0, 0] == .clear)
    #expect(result[0, 1] == bitmap[1, 0])
    #expect(result[1, 2] == bitmap[2, 1])
    #expect(result[2, 1] == .clear)
}

@Test func nearestScalingRepeatsPixels() {
    var bitmap = Bitmap(width: 2, height: 1, fill: red)
    bitmap[1, 0] = blue
    // Scaling is around the centre, so move the result back to the corner.
    let transform = LayerTransform(x: 1, y: 0.5, scaleX: 2, scaleY: 2)
    let result = render(raster(bitmap, transform), width: 4, height: 2)
    #expect(rows(result) == [[red, red, blue, blue], [red, red, blue, blue]])
}

@Test func flippingAndQuarterTurns() {
    var bitmap = Bitmap(width: 3, height: 1, fill: red)
    bitmap[1, 0] = green
    bitmap[2, 0] = blue
    let flipped = render(raster(bitmap, LayerTransform(scaleX: -1)), width: 3, height: 1)
    #expect(rows(flipped) == [[blue, green, red]])
    // Clockwise: the left end goes to the top.
    let turned = render(raster(bitmap, LayerTransform(y: 1, rotation: .pi / 2)), width: 3, height: 3)
    #expect(rows(turned).map { $0[1] } == [red, green, blue])
    #expect(rows(turned).allSatisfy { $0[0] == .clear && $0[2] == .clear })
}

@Test func quarterTurnsKeepEveryPixelWhenEdgesFallBetweenPixels() {
    let bitmap = noise(width: 3, height: 2, seed: 9)
    for turns in 1...3 {
        let transform = LayerTransform(x: 2, y: 2, rotation: Double(turns) * .pi / 2)
        let result = render(raster(bitmap, transform), width: 7, height: 7)
        let kept = Set(rows(result).joined()).subtracting([.clear])
        #expect(kept == Set(rows(bitmap).joined()), "\(turns) quarter turns")
    }
}

@Test func smoothSamplingBlendsNeighbours() {
    let bitmap = Bitmap(width: 2, height: 1, fill: .white)
    let layer = raster(bitmap, LayerTransform(x: 0.5, resampling: .smooth))
    let result = render(layer, width: 3, height: 1)
    let alphas = rows(result)[0].map(\.a)
    #expect(alphas[1] == 255)
    #expect((1...254).contains(alphas[0]) && (1...254).contains(alphas[2]), "edges are partly covered")
}

@Test func unusableTransformsDrawNothing() {
    let bitmap = Bitmap(width: 2, height: 2, fill: red)
    for transform in [
        LayerTransform(scaleX: 0), LayerTransform(x: .nan), LayerTransform(rotation: .infinity),
        LayerTransform(x: 1e300), LayerTransform(y: -1e300, scaleY: 1e200), LayerTransform(scaleX: 5e-324),
    ] {
        #expect(render(raster(bitmap, transform), width: 2, height: 2) == Bitmap(width: 2, height: 2))
    }
}

@Test func partialRedrawMatchesAFullRedraw() {
    var doc = PaintDocument(size: PixelSize(width: 24, height: 20))
    doc.add(raster(noise(width: 10, height: 8, seed: 2), LayerTransform(x: 3, y: 2)))
    doc.add(raster(
        noise(width: 9, height: 9, seed: 3),
        LayerTransform(x: 6.3, y: 5, scaleX: 1.4, scaleY: -0.8, rotation: 0.6, resampling: .smooth)))
    let id = doc.activeLayerID
    doc.update(id) { $0.blendMode = .multiply }

    for resampling in Resampling.allCases {
        doc.update(id) { $0.transform.resampling = resampling }
        var image = Compositor.flatten(doc)
        let area = doc.update(id) {
            $0.transform.x += 3
            $0.transform.rotation += 1
        }!
        Compositor.redraw(doc, in: &image, area: area)
        #expect(image == Compositor.flatten(doc))
    }
}

@Test(arguments: Resampling.allCases)
func drawingInStripsGivesTheSameImage(resampling: Resampling) {
    var doc = PaintDocument(size: PixelSize(width: 90, height: 80))
    for (i, mode) in BlendMode.allCases.enumerated() {
        var layer = raster(
            noise(width: 50, height: 40, seed: UInt64(i)),
            LayerTransform(
                x: Double(i) * 3.3, y: Double(i) * 2.7, scaleX: 1.3, scaleY: 0.4 + Double(i) / 5,
                rotation: Double(i), resampling: resampling))
        layer.blendMode = mode
        layer.opacity = 0.7
        doc.add(layer)
    }
    var whole = Bitmap(size: doc.size)
    Compositor.draw(doc, on: &whole, area: doc.bounds, strips: 1)
    for strips in [2, 3, 7, 16, 80, 500] {
        var image = Bitmap(size: doc.size)
        Compositor.draw(doc, on: &image, area: doc.bounds, strips: strips)
        #expect(image == whole, "\(strips) strips")
    }
}

@Test func redrawLeavesTheRestAlone() {
    let doc = PaintDocument(size: PixelSize(width: 3, height: 1))
    var image = Bitmap(width: 3, height: 1, fill: red)
    Compositor.redraw(doc, in: &image, area: PixelRect(x: 1, y: 0, width: 1, height: 1))
    #expect(rows(image) == [[red, .white, red]])
}

/// The W3C compositing formula in full precision, for one channel.
private func reference(_ mode: BlendMode, backdrop: UInt8, _ backdropAlpha: UInt8, source: UInt8, _ sourceAlpha: UInt8) -> Double {
    let ab = Double(backdropAlpha) / 255, sa = Double(sourceAlpha) / 255
    let b = ab == 0 ? 0 : Double(backdrop) / Double(backdropAlpha)
    let s = sa == 0 ? 0 : Double(source) / Double(sourceAlpha)
    func hardLight(_ b: Double, _ s: Double) -> Double {
        s <= 0.5 ? 2 * b * s : 1 - 2 * (1 - b) * (1 - s)
    }
    let blended: Double =
        switch mode {
        case .normal: s
        case .multiply: b * s
        case .screen: 1 - (1 - b) * (1 - s)
        case .overlay: hardLight(s, b)
        case .darken: min(b, s)
        case .lighten: max(b, s)
        case .colorDodge: b == 0 ? 0 : s == 1 ? 1 : min(1, b / (1 - s))
        case .colorBurn: b == 1 ? 1 : s == 0 ? 0 : 1 - min(1, (1 - b) / s)
        case .hardLight: hardLight(b, s)
        case .softLight:
            if s <= 0.5 {
                b - (1 - 2 * s) * b * (1 - b)
            } else if b <= 0.25 {
                b + (2 * s - 1) * (((16 * b - 12) * b + 4) * b - b)
            } else {
                b + (2 * s - 1) * (b.squareRoot() - b)
            }
        case .difference: abs(b - s)
        }
    return 255 * ((1 - ab) * sa * s + (1 - sa) * ab * b + sa * ab * blended)
}

/// The largest difference between our result and the W3C formula.
private func worstDifference(_ mode: BlendMode, backdrop: Bitmap, source: Bitmap) -> Double {
    var top = raster(source)
    top.blendMode = mode
    let result = Compositor.flatten(PaintDocument(size: backdrop.size, layers: [raster(backdrop), top])!)
    var worst = 0.0
    for y in 0..<backdrop.height {
        for x in 0..<backdrop.width {
            let b = backdrop[x, y], s = source[x, y], r = result[x, y]
            for (b8, s8, r8) in [(b.r, s.r, r.r), (b.g, s.g, r.g), (b.b, s.b, r.b)] {
                worst = max(worst, abs(reference(mode, backdrop: b8, b.a, source: s8, s.a) - Double(r8)))
            }
        }
    }
    return worst
}

@Test(arguments: BlendMode.allCases)
func blendModesDoWhatTheirNamesSay(mode: BlendMode) {
    var backdrop = noise(width: 128, height: 128, seed: 6)
    var source = noise(width: 128, height: 128, seed: 7)
    // Core Graphics has its own versions of dodge and burn on see-through pixels, and
    // of soft light with a bright source. Elsewhere they match the W3C formulas.
    if [.colorDodge, .colorBurn, .softLight].contains(mode) {
        for y in 0..<128 {
            for x in 0..<128 {
                let b = backdrop[x, y], s = source[x, y]
                let shift: UInt8 = mode == .softLight ? 1 : 0
                backdrop[x, y] = Pixel(red: b.r, green: b.g, blue: b.b)
                source[x, y] = Pixel(red: s.r >> shift, green: s.g >> shift, blue: s.b >> shift)
            }
        }
    }
    // Core Graphics rounds more than once, so allow a little over one level.
    #expect(worstDifference(mode, backdrop: backdrop, source: source) <= 2)
}

@Test func canvasPositionsMapToLayerPixels() {
    var random = SeededGenerator(state: 3)
    let bitmap = noise(width: 12, height: 9, seed: 8)
    for _ in 0..<50 {
        let layer = raster(bitmap, LayerTransform(
            x: .random(in: -5...20, using: &random), y: .random(in: -5...20, using: &random),
            scaleX: .random(in: 2...3, using: &random), scaleY: .random(in: -3 ... -2, using: &random),
            rotation: .random(in: 0...7, using: &random)))
        let image = render(layer, width: 40, height: 40)
        var matches = 0, total = 0
        for y in 0..<40 {
            for x in 0..<40 {
                let p = layer.pixel(at: CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5))!
                guard bitmap.bounds.contains(p) else { continue }
                total += 1
                if image[x, y] == bitmap[p.x, p.y] { matches += 1 }
            }
        }
        // Positions right on the line between two pixels can go either way.
        #expect(Double(matches) >= Double(total) * 0.95)
    }
    #expect(raster(bitmap, LayerTransform(scaleX: 0)).pixel(at: .zero) == nil)
}

@Test func partsOfABitmapAsImages() {
    let bitmap = noise(width: 6, height: 5, seed: 1)
    let part = Bitmap(bitmap.makeImage(of: PixelRect(x: 4, y: 3, width: 9, height: 9))!)
    #expect(part.size == PixelSize(width: 2, height: 2))
    #expect(part[0, 0] == bitmap[4, 3] && part[1, 1] == bitmap[5, 4])
    #expect(bitmap.makeImage(of: PixelRect(x: 6, y: 0, width: 1, height: 1)) == nil)
}

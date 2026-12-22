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
    #expect(rows(result)[0].map(\.a) == [128, 255, 128])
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

@Test(arguments: BlendMode.allCases)
func blendingMatchesTheSpecification(mode: BlendMode) {
    let backdrop = noise(width: 128, height: 128, seed: 6)
    let source = noise(width: 128, height: 128, seed: 7)
    var top = raster(source)
    top.blendMode = mode
    let result = Compositor.flatten(PaintDocument(size: backdrop.size, layers: [raster(backdrop), top])!)

    var worst = 0.0
    for y in 0..<128 {
        for x in 0..<128 {
            let b = backdrop[x, y], s = source[x, y], r = result[x, y]
            for (b8, s8, r8) in [(b.r, s.r, r.r), (b.g, s.g, r.g), (b.b, s.b, r.b)] {
                worst = max(worst, abs(reference(mode, backdrop: b8, b.a, source: s8, s.a) - Double(r8)))
            }
        }
    }
    // Rounding to 8 bits accounts for 0.5.
    #expect(worst <= 0.51, "largest channel difference")
}

/// Core Graphics uses other formulas for soft light, and for dodge and burn on
/// see-through pixels, so those are only checked against the specification.
private let modesSharedWithCoreGraphics = BlendMode.allCases.filter {
    ![.softLight, .colorDodge, .colorBurn].contains($0)
}

@Test(arguments: modesSharedWithCoreGraphics)
func blendingMatchesCoreGraphics(mode: BlendMode) throws {
    let backdrop = noise(width: 64, height: 64, seed: 4)
    let source = noise(width: 64, height: 64, seed: 5)
    var top = raster(source)
    top.blendMode = mode
    let ours = Compositor.flatten(PaintDocument(size: backdrop.size, layers: [raster(backdrop), top])!)

    let context = try cgContext(backdrop)
    context.setBlendMode(mode.cgBlendMode)
    let image = try #require(try cgContext(source).makeImage())
    context.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
    let theirs = try #require(context.data).bindMemory(to: UInt8.self, capacity: 64 * 64 * 4)

    var worst = 0
    for y in 0..<64 {
        for x in 0..<64 {
            let p = ours[x, y], i = (y * 64 + x) * 4
            for (c, value) in [p.r, p.g, p.b, p.a].enumerated() {
                worst = max(worst, abs(Int(value) - Int(theirs[i + c])))
            }
        }
    }
    #expect(worst <= 2, "largest channel difference")
}

private func cgContext(_ bitmap: Bitmap) throws -> CGContext {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: nil, width: bitmap.width, height: bitmap.height, bitsPerComponent: 8,
        bytesPerRow: bitmap.width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let data = try #require(context.data).bindMemory(to: UInt8.self, capacity: bitmap.width * bitmap.height * 4)
    for y in 0..<bitmap.height {
        for x in 0..<bitmap.width {
            let p = bitmap[x, y], i = (y * bitmap.width + x) * 4
            (data[i], data[i + 1], data[i + 2], data[i + 3]) = (p.r, p.g, p.b, p.a)
        }
    }
    return context
}

extension BlendMode {
    fileprivate var cgBlendMode: CGBlendMode {
        switch self {
        case .normal: .normal
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .darken: .darken
        case .lighten: .lighten
        case .colorDodge: .colorDodge
        case .colorBurn: .colorBurn
        case .hardLight: .hardLight
        case .softLight: .softLight
        case .difference: .difference
        }
    }
}

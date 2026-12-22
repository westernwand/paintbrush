// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import PaintCore

private let red = Pixel(red: 255, green: 0, blue: 0)
private let blue = Pixel(red: 0, green: 0, blue: 255)
private let canvas = PixelSize(width: 8, height: 6)

private func layer(_ name: String, _ bitmap: Bitmap, x: Double = 0, y: Double = 0) -> Layer {
    Layer(name: name, content: .raster(bitmap), transform: LayerTransform(x: x, y: y))
}

/// Pixels that are all different.
private func pattern(_ width: Int, _ height: Int) -> Bitmap {
    var bitmap = Bitmap(width: width, height: height)
    for y in 0..<height {
        for x in 0..<width { bitmap[x, y] = Pixel(red: UInt8(x * 40), green: UInt8(y * 40), blue: 200) }
    }
    return bitmap
}

private func largestDifference(_ a: Bitmap, _ b: Bitmap) -> Int {
    var result = 0
    for y in 0..<a.height {
        for x in 0..<a.width {
            let p = a[x, y], q = b[x, y]
            for (m, n) in [(p.r, q.r), (p.g, q.g), (p.b, q.b), (p.a, q.a)] {
                result = max(result, abs(Int(m) - Int(n)))
            }
        }
    }
    return result
}

@Test func coveringTheCanvasLooksTheSame() throws {
    let whole = layer("Whole", Bitmap(size: canvas, fill: red))
    #expect(whole.covering(canvas) == whole, "nothing to do")

    let part = layer("Part", pattern(3, 2), x: 7, y: -1)
    let covering = part.covering(canvas)
    #expect(covering.id == part.id && covering.canvasBounds == PixelRect(x: 0, y: -1, width: 10, height: 7))
    #expect(covering.bitmap[7, 0] == part.bitmap[0, 0] && covering.bitmap[9, 1] == part.bitmap[2, 1])
    #expect(covering.bitmap[6, 0] == .clear)

    var turned = part
    turned.transform = LayerTransform(x: 2, y: 2, scaleX: 1.5, scaleY: 2, rotation: 0.5)
    let before = try #require(PaintDocument(size: canvas, layers: [turned]))
    let after = try #require(PaintDocument(size: canvas, layers: [turned.covering(canvas)]))
    #expect(Compositor.flatten(before) == Compositor.flatten(after))
    #expect(layer("Empty", Bitmap(width: 1, height: 1)).covering(canvas).bitmap == Bitmap(size: canvas))
}

@Test(arguments: [Resampling.nearest, .smooth])
func alignedTurnsAndFlipsAreExact(resampling: Resampling) {
    let source = pattern(3, 2)
    func stamped(_ change: (inout LayerTransform) -> Void) -> (Bitmap, PixelRect) {
        var transform = LayerTransform(x: 2, y: 2, resampling: resampling)
        change(&transform)
        transform = transform.aligned(for: source.size)
        var result = Bitmap(size: canvas)
        result.stamp(source, with: transform)
        let box = transform.box(of: source.size)
        #expect(result.visibleBounds == box)
        return (result, box)
    }
    let (flipped, _) = stamped { $0.scaleX = -1 }
    #expect(flipped[2, 2] == source[2, 0] && flipped[4, 3] == source[0, 1])
    let (upsideDown, _) = stamped { $0.scaleY = -1 }
    #expect(upsideDown[2, 2] == source[0, 1])

    let (turned, box) = stamped { $0.rotation = .pi / 2 }
    #expect(box.width == 2 && box.height == 3)
    for y in 0..<2 {
        for x in 0..<3 { #expect(turned[box.maxX - 1 - y, box.y + x] == source[x, y]) }
    }
}

@Test func stampingAtTwiceTheSizeRepeatsPixels() {
    let source = pattern(3, 2)
    let transform = LayerTransform(x: 1.5, y: 1, scaleX: 2, scaleY: 2).aligned(for: source.size)
    var result = Bitmap(size: canvas)
    result.stamp(source, with: transform)
    let box = transform.box(of: source.size)
    #expect(box == PixelRect(x: 0, y: 0, width: 6, height: 4))
    for y in 0..<4 { for x in 0..<6 { #expect(result[x, y] == source[x / 2, y / 2]) } }
}

@Test func mergingDownKeepsTheLook() throws {
    var top = layer("Top", Bitmap(width: 4, height: 4, fill: blue), x: 6, y: 1)
    top.opacity = 0.5
    var lower = layer("Lower", Bitmap(size: canvas))
    lower.modifyBitmap { $0.fill(PixelRect(x: 2, y: 0, width: 5, height: 5), with: red) }
    lower.opacity = 0.8
    var document = try #require(PaintDocument(
        size: canvas, layers: [layer("Background", Bitmap(size: canvas, fill: .white)), lower, top]))
    let before = Compositor.flatten(document)
    let merged = document.mergeDown(top.id)
    #expect(merged)
    #expect(document.layers.map(\.name) == ["Background", "Lower"] && document.activeLayerID == lower.id)
    #expect(largestDifference(before, Compositor.flatten(document)) <= 2)
    #expect(document.activeLayer.canvasBounds.maxX == 10, "pixels outside the canvas are kept")

    #expect(!document.canMergeDown(document.layers[0].id), "nothing below")
    document.update(document.layers[0].id) { $0.isLocked = true }
    #expect(!document.canMergeDown(lower.id))
}

@Test func mergingDownKeepsTheLowerBlendMode() throws {
    var lower = layer("Lower", Bitmap(size: canvas, fill: red))
    lower.blendMode = .multiply
    let top = layer("Top", Bitmap(width: 2, height: 2, fill: blue))
    var document = try #require(PaintDocument(
        size: canvas, layers: [layer("Background", Bitmap(size: canvas, fill: red)), lower, top]))
    document.mergeDown(top.id)
    #expect(document.activeLayer.blendMode == .multiply)
    #expect(document.activeLayer.bitmap[0, 0] == blue && document.activeLayer.bitmap[5, 5] == red)
}

@Test func mergingVisibleAndFlattening() throws {
    var hidden = layer("Hidden", Bitmap(size: canvas, fill: red))
    hidden.isVisible = false
    var top = layer("Top", Bitmap(width: 3, height: 3, fill: blue))
    top.blendMode = .difference
    let bottom = layer("Bottom", Bitmap(size: canvas, fill: .white))
    let document = try #require(PaintDocument(size: canvas, layers: [bottom, hidden, top]))
    let before = Compositor.flatten(document)

    var merged = document
    merged.mergeVisible()
    #expect(merged.layers.map(\.name) == ["Bottom", "Hidden"] && Compositor.flatten(merged) == before)
    #expect(!merged.canMergeVisible)

    var flat = document
    flat.flatten()
    #expect(flat.layers.count == 1 && Compositor.flatten(flat) == before && !flat.canFlatten)

    var editor = DocumentEditor(document)
    editor.perform("Flatten Image") { document in document.flatten() }
    editor.undo()
    #expect(editor.document.layers == document.layers)
}

@Test func newLayersGetUnusedNames() {
    var document = PaintDocument(size: canvas)
    #expect(document.nextLayerName == "Layer 1")
    document.add(layer("Layer 2", Bitmap(size: canvas)))
    #expect(document.nextLayerName == "Layer 3")
}

@Test func thumbnailsKeepTheShapeOfTheCanvas() {
    let image = layer("A", Bitmap(width: 400, height: 100, fill: red))
        .thumbnail(canvas: PixelSize(width: 400, height: 200), side: 40)
    #expect(image.width == 40 && image.height == 20)
    let bitmap = Bitmap(image)
    #expect(bitmap[20, 5] == red && bitmap[20, 15] == .clear)
    #expect(layer("B", Bitmap(size: canvas)).thumbnail(canvas: canvas, side: 40).width == 8, "never enlarged")
}

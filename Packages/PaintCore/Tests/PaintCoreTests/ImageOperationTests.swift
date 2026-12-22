// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import PaintCore

private let red = Pixel(red: 255, green: 0, blue: 0)
private let blue = Pixel(red: 0, green: 0, blue: 255)

/// A white 6 × 4 canvas under a layer that reaches outside it, whose pixels all differ.
private func makeDocument() -> PaintDocument {
    var document = PaintDocument(size: PixelSize(width: 6, height: 4))
    var pixels = Bitmap(width: 10, height: 7)
    for y in 0..<7 { for x in 0..<10 { pixels[x, y] = Pixel(red: UInt8(x * 20), green: UInt8(y * 30), blue: 9) } }
    var layer = Layer(name: "Top", content: .raster(pixels), transform: LayerTransform(x: -2, y: -1))
    layer.isLocked = true
    document.add(layer)
    return document
}

@Test(arguments: Turn.allCases)
func turningMovesEveryPixel(turn: Turn) {
    let original = makeDocument()
    let before = Compositor.flatten(original)
    var document = original
    document.turn(turn)
    let after = Compositor.flatten(document)
    #expect(after.size == (turn.isQuarter ? PixelSize(width: 4, height: 6) : original.size))
    for y in 0..<4 {
        for x in 0..<6 {
            let moved = switch turn {
            case .flipHorizontal: after[5 - x, y]
            case .flipVertical: after[x, 3 - y]
            case .right: after[3 - y, x]
            case .left: after[y, 5 - x]
            }
            #expect(moved == before[x, y])
        }
    }
    #expect(document.activeLayerID == original.activeLayerID && document.layers[1].isLocked)
    // Turning back restores everything, also outside the canvas.
    let back: Turn = turn == .right ? .left : turn == .left ? .right : turn
    document.turn(back)
    #expect(document == original)
}

@Test func resizingTheCanvas() {
    let original = makeDocument()
    var document = original
    document.resizeCanvas(to: PixelSize(width: 10, height: 8), offset: PixelPoint(x: 3, y: 2), fill: blue)
    let image = Compositor.flatten(document)
    let before = Compositor.flatten(original)
    for y in 0..<4 { for x in 0..<6 { #expect(image[x + 3, y + 2] == before[x, y]) } }
    #expect(image[0, 0] == blue && image[9, 0] == blue && image[0, 7] == blue)
    #expect(image[1, 1] == original.layers[1].bitmap[0, 0], "what was outside is uncovered")
    #expect(document.layers[0].bitmap[5, 4] == .white)

    document = original
    document.resizeCanvas(to: PixelSize(width: 2, height: 2), offset: PixelPoint(x: -1, y: -1))
    #expect(Compositor.flatten(document)[0, 0] == before[1, 1])
    document.resizeCanvas(to: original.size, offset: PixelPoint(x: 1, y: 1))
    #expect(Compositor.flatten(document) == before, "nothing was lost")
}

@Test func croppingDiscardsTheRest() {
    var document = makeDocument()
    let before = Compositor.flatten(document)
    document.crop(to: PixelRect(x: 2, y: 1, width: 3, height: 9))
    let image = Compositor.flatten(document)
    #expect(image.size == PixelSize(width: 3, height: 3))
    for y in 0..<3 { for x in 0..<3 { #expect(image[x, y] == before[x + 2, y + 1]) } }
    #expect(document.layers.allSatisfy { $0.bitmap.size == document.size })
    let cropped = document
    document.crop(to: document.bounds)
    document.crop(to: PixelRect(x: 50, y: 0, width: 5, height: 5))
    #expect(document == cropped)
}

@Test(arguments: Resampling.allCases)
func resizingTheImage(resampling: Resampling) {
    var document = PaintDocument(size: PixelSize(width: 40, height: 30))
    document.draw { $0.fill(PixelRect(x: 0, y: 0, width: 20, height: 30), with: red); return $0.bounds }
    for size in [PixelSize(width: 80, height: 45), PixelSize(width: 13, height: 7), PixelSize(width: 1, height: 1)] {
        var resized = document
        resized.resizeImage(to: size, resampling: resampling)
        let image = Compositor.flatten(resized)
        #expect(image.size == size)
        var opaque = true
        for y in 0..<size.height { for x in 0..<size.width where image[x, y].a != 255 { opaque = false } }
        #expect(opaque, "no see-through edges at \(size)")
        if size.width > 1 { #expect(image[0, 0] == red && image[size.width - 1, size.height - 1] == .white) }
    }
}

@Test func scalingUpRepeatsPixelsOnEveryLayer() {
    let original = makeDocument()
    let before = Compositor.flatten(original)
    var document = original
    document.resizeImage(to: PixelSize(width: 12, height: 8), resampling: .nearest)
    let after = Compositor.flatten(document)
    for y in 0..<8 { for x in 0..<12 { #expect(after[x, y] == before[x / 2, y / 2]) } }
}

@Test func sizeChangesCanBeUndone() {
    let original = makeDocument()
    var editor = DocumentEditor(original)
    editor.perform("Turn") { $0.turn(.right) }
    editor.perform("Canvas") { $0.resizeCanvas(to: PixelSize(width: 20, height: 3)) }
    editor.perform("Scale") { $0.resizeImage(to: PixelSize(width: 7, height: 9), resampling: .smooth) }
    editor.perform("Crop") { $0.crop(to: PixelRect(x: 1, y: 1, width: 2, height: 2)) }
    let last = editor.document
    for _ in 0..<4 { editor.undo() }
    #expect(editor.document == original)
    for _ in 0..<4 { editor.redo() }
    #expect(editor.document == last)
}

@Test func invertingColors() {
    var bitmap = Bitmap(width: 3, height: 1, fill: .white)
    bitmap[1, 0] = Pixel(red: 255, green: 0, blue: 0, alpha: 100)
    let before = bitmap
    bitmap.invertColors(in: PixelRect(x: 0, y: 0, width: 2, height: 1))
    #expect(bitmap[0, 0] == .black && bitmap[2, 0] == .white)
    #expect(bitmap[1, 0] == Pixel(red: 0, green: 255, blue: 255, alpha: 100))
    bitmap.invertColors(in: PixelRect(x: -5, y: 0, width: 7, height: 4))
    #expect(bitmap == before)
}

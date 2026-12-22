// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing
@testable import PaintCore

private func layer(_ name: String) -> Layer {
    Layer(name: name, content: .raster(Bitmap(width: 2, height: 2)))
}

private let size = PixelSize(width: 4, height: 4)

@Test func newLayersGoAboveTheActiveOne() {
    var doc = PaintDocument(size: size)
    let bottom = doc.activeLayerID
    doc.add(layer("A"))
    doc.activate(bottom)
    doc.add(layer("B"))
    #expect(doc.layers.map(\.name) == ["Background", "B", "A"])
    #expect(doc.activeLayer.name == "B")
}

@Test func removingKeepsAnActiveLayer() {
    var doc = PaintDocument(size: size)
    let bottom = doc.activeLayerID
    doc.add(layer("A"))
    let a = doc.activeLayerID
    doc.add(layer("B"))
    #expect(doc.remove(doc.activeLayerID)?.name == "B")
    #expect(doc.activeLayerID == a)
    doc.activate(bottom)
    doc.remove(bottom)
    #expect(doc.activeLayerID == a)
    #expect(doc.remove(a) == nil)
    #expect(doc.layers.count == 1)
}

@Test func movingReordersAndKeepsTheActiveLayer() {
    var doc = PaintDocument(size: size)
    let bottom = doc.activeLayerID
    doc.add(layer("A"))
    doc.add(layer("B"))
    doc.move(bottom, to: 1)
    #expect(doc.layers.map(\.name) == ["A", "Background", "B"])
    doc.move(bottom, to: 99)
    #expect(doc.layers.map(\.name) == ["A", "B", "Background"])
    #expect(doc.activeLayer.name == "B")
}

@Test func invalidLayerStacksAreRejected() {
    let a = layer("A")
    #expect(PaintDocument(size: size, layers: []) == nil)
    #expect(PaintDocument(size: size, layers: [a, a]) == nil)
    #expect(PaintDocument(size: PixelSize(width: 0, height: 4), layers: [a]) == nil)
    #expect(PaintDocument(size: size, layers: [a, a.duplicated(name: "A copy")]) != nil)
}

@Test func opacityIsLimited() {
    var a = layer("A")
    a.opacity = 3
    #expect(a.opacity == 1)
    a.opacity = -1
    #expect(a.opacity == 0)
    a.opacity = .nan
    #expect(a.opacity == 1)
}

@Test func updatingReportsTheOldAndNewArea() {
    var doc = PaintDocument(size: size)
    doc.add(layer("A"))
    let area = doc.update(doc.activeLayerID) { $0.transform.x = 1 }
    #expect(area == PixelRect(x: 0, y: 0, width: 3, height: 2))
    let gone = doc.remove(doc.activeLayerID)!
    #expect(doc.update(gone.id) { $0.opacity = 0 } == nil)
}

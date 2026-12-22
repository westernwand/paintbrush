// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing
@testable import PaintCore

private let red = Pixel(red: 255, green: 0, blue: 0)
private let blue = Pixel(red: 0, green: 0, blue: 255)
private let seeThrough = Pixel(red: 255, green: 0, blue: 0, alpha: 128)

private func point(_ x: Int, _ y: Int) -> PixelPoint { PixelPoint(x: x, y: y) }

/// The bitmap as text, with `#` wherever it isn't transparent.
private func art(_ bitmap: Bitmap) -> [String] {
    (0..<bitmap.height).map { y in
        String((0..<bitmap.width).map { bitmap[$0, y].a > 0 ? "#" : "." })
    }
}

/// Checks that nothing outside `area` changed.
private func onlyChanged(_ area: PixelRect, from old: Bitmap, to new: Bitmap) -> Bool {
    var expected = old
    expected.copy(area, from: new)
    return expected == new
}

// MARK: Shapes

@Test func thinLinesHaveOnePixelPerStep() {
    var bitmap = Bitmap(width: 9, height: 5)
    bitmap.draw(.line(from: point(0, 0), to: point(8, 4)), stroke: .color(red))
    for x in 0..<9 { #expect((0..<5).count { bitmap[x, $0] == red } == 1, "column \(x)") }
    #expect(bitmap[0, 0] == red && bitmap[8, 4] == red)
}

@Test(arguments: 1...6)
func straightLinesAreExactlyAsWideAsAsked(width: Int) {
    var bitmap = Bitmap(width: 30, height: 20)
    let area = bitmap.draw(.line(from: point(8, 10), to: point(20, 10)), stroke: .color(red), width: width)
    #expect((0..<20).count { bitmap[14, $0] == red } == width)
    #expect(onlyChanged(area, from: Bitmap(width: 30, height: 20), to: bitmap))
}

@Test func outlinesAndFillsCoverTheSameBox() {
    var outline = Bitmap(width: 7, height: 6)
    outline.draw(.rectangle(from: point(5, 4), to: point(1, 1)), stroke: .color(red))
    #expect(art(outline) == [".......", ".#####.", ".#...#.", ".#...#.", ".#####.", "......."])
    var fill = Bitmap(width: 7, height: 6)
    let area = fill.draw(.rectangle(from: point(1, 1), to: point(5, 4)), fill: .color(red))
    #expect(art(fill) == [".......", ".#####.", ".#####.", ".#####.", ".#####.", "......."])
    #expect(area == PixelRect(x: 1, y: 1, width: 5, height: 4))
}

@Test func outlineAndFillTogether() {
    var bitmap = Bitmap(width: 5, height: 5)
    bitmap.draw(.rectangle(from: point(0, 0), to: point(4, 4)), stroke: .color(red), fill: .color(blue))
    #expect(bitmap[0, 2] == red && bitmap[4, 4] == red)
    #expect(bitmap[1, 1] == blue && bitmap[3, 3] == blue)
}

@Test func ellipsesAreSymmetricalAndReachTheEdges() {
    for (stroke, fill) in [(Paint.color(red), nil), (nil, Paint.color(red))] as [(Paint?, Paint?)] {
        var bitmap = Bitmap(width: 13, height: 9)
        bitmap.draw(.ellipse(from: point(1, 1), to: point(11, 7)), stroke: stroke, fill: fill)
        let rows = art(bitmap)
        #expect(rows == rows.reversed())
        #expect(rows == rows.map { String($0.reversed()) })
        #expect(bitmap[6, 1] == red && bitmap[1, 4] == red && bitmap[1, 1] == .clear)
        #expect(!rows[0].contains("#"))
    }
}

@Test func roundedRectanglesLoseTheirCorners() {
    var bitmap = Bitmap(width: 40, height: 30)
    bitmap.draw(.roundedRectangle(from: point(0, 0), to: point(39, 29)), fill: .color(red))
    #expect(bitmap[0, 0] == .clear && bitmap[39, 29] == .clear)
    #expect(bitmap[20, 0] == red && bitmap[0, 15] == red)
}

@Test func curvesStartAndEndWhereAsked() {
    var bitmap = Bitmap(width: 20, height: 20)
    let shape = Shape.curve(
        from: point(2, 15), to: point(17, 15), control1: point(2, 0), control2: point(17, 0))
    let area = bitmap.draw(shape, stroke: .color(red), fill: .color(blue))
    #expect(bitmap[2, 15] == red && bitmap[17, 15] == red)
    #expect(bitmap[10, 10] == .clear, "curves aren't filled")
    #expect(area.y > 0, "the area follows the curve, not its control points")
    #expect(onlyChanged(area, from: Bitmap(width: 20, height: 20), to: bitmap))
}

@Test func singlePixelShapes() {
    for shape in [
        Shape.line(from: point(1, 1), to: point(1, 1)),
        .rectangle(from: point(1, 1), to: point(1, 1)),
    ] {
        var bitmap = Bitmap(width: 3, height: 3)
        bitmap.draw(shape, stroke: .color(red))
        #expect(art(bitmap) == ["...", ".#.", "..."])
    }
}

@Test(arguments: 1...10)
func theReportedAreaIsNeverTooSmall(seed: UInt64) {
    var random = SeededGenerator(state: seed)
    let base = Bitmap(width: 40, height: 40, fill: .white)
    func anywhere() -> PixelPoint {
        point(.random(in: -10...50, using: &random), .random(in: -10...50, using: &random))
    }
    for _ in 0..<100 {
        let a = anywhere(), b = anywhere()
        let shape: Shape = [
            .line(from: a, to: b), .rectangle(from: a, to: b), .roundedRectangle(from: a, to: b),
            .ellipse(from: a, to: b), .curve(from: a, to: b, control1: anywhere(), control2: anywhere()),
        ].randomElement(using: &random)!
        let width = Int.random(in: 1...9, using: &random)
        let outlined = Bool.random(using: &random)
        var bitmap = base
        let area = bitmap.draw(shape, stroke: outlined ? .color(red) : nil, fill: .color(blue), width: width)
        #expect(onlyChanged(area, from: base, to: bitmap), "\(shape), width \(width)")
    }
}

@Test(arguments: 1...10)
func brushStrokesReportTheirAreaAndStayOneCoat(seed: UInt64) {
    var random = SeededGenerator(state: seed)
    for _ in 0..<10 {
        var bitmap = Bitmap(width: 40, height: 40, fill: .white)
        let width = Int.random(in: 1...9, using: &random)
        var stroke = BrushStroke(on: bitmap, paint: .color(seeThrough), width: width)
        for _ in 0..<10 {
            let before = bitmap
            let to = point(.random(in: -5...45, using: &random), .random(in: -5...45, using: &random))
            let area = stroke.move(to: to, on: &bitmap)
            #expect(onlyChanged(area, from: before, to: bitmap), "width \(width)")
        }
        var colors: Set<Pixel> = []
        for y in 0..<40 { for x in 0..<40 { colors.insert(bitmap[x, y]) } }
        #expect(colors.count <= 2, "white and one shade of red")
    }
}

// MARK: Paint

@Test func erasingMakesPixelsTransparent() {
    var bitmap = Bitmap(width: 3, height: 1, fill: .white)
    bitmap.draw(.line(from: point(1, 0), to: point(1, 0)), stroke: .erase)
    #expect(art(bitmap) == ["#.#"])
}

@Test func preservingAlphaOnlyPaintsWhatIsThere() {
    var bitmap = Bitmap(width: 3, height: 1)
    bitmap[1, 0] = Pixel(red: 0, green: 0, blue: 255, alpha: 128)
    let before = bitmap
    let locked = Paint(.color(red), preservesAlpha: true)
    bitmap.draw(.rectangle(from: point(0, 0), to: point(2, 0)), fill: locked)
    #expect(bitmap[0, 0] == .clear)
    #expect(bitmap[1, 0] == seeThrough)

    var erased = before
    #expect(erased.draw(.rectangle(from: point(0, 0), to: point(2, 0)),
        fill: Paint(.erase, preservesAlpha: true)).isEmpty)
    #expect(erased == before)
}

@Test func componentsUndoPremultiplying() {
    let c = Pixel(red: 200, green: 100, blue: 0, alpha: 128).components
    #expect(abs(Int(c.red) - 200) <= 1 && abs(Int(c.green) - 100) <= 1 && c.blue == 0 && c.alpha == 128)
    #expect(Pixel.clear.components.alpha == 0)
}

// MARK: Brush

@Test func crossingAStrokeDoesNotDarkenIt() {
    var bitmap = Bitmap(width: 20, height: 20, fill: .white)
    var stroke = BrushStroke(on: bitmap, paint: .color(seeThrough), width: 3)
    for p in [point(3, 10), point(16, 10), point(10, 3), point(10, 16), point(3, 10)] {
        let before = bitmap
        let area = stroke.move(to: p, on: &bitmap)
        #expect(onlyChanged(area, from: before, to: bitmap))
    }
    var colors: Set<Pixel> = []
    for y in 0..<20 { for x in 0..<20 { colors.insert(bitmap[x, y]) } }
    #expect(colors.count == 2, "white and one shade of red")
    #expect(bitmap[10, 10] != .white)
}

@Test func aClickMakesADot() {
    var bitmap = Bitmap(width: 5, height: 5)
    var stroke = BrushStroke(on: bitmap, paint: .color(red), width: 1)
    stroke.move(to: point(2, 2), on: &bitmap)
    #expect(art(bitmap) == [".....", ".....", "..#..", ".....", "....."])
}

@Test func erasingWithABrush() {
    var bitmap = Bitmap(width: 5, height: 1, fill: .white)
    var stroke = BrushStroke(on: bitmap, paint: .erase, width: 1)
    stroke.move(to: point(1, 0), on: &bitmap)
    stroke.move(to: point(3, 0), on: &bitmap)
    #expect(art(bitmap) == ["#...#"])
}

// MARK: Airbrush

@Test func theAirbrushStaysInItsCircleAndBuildsUp() {
    var random = SeededGenerator(state: 1)
    var bitmap = Bitmap(width: 41, height: 41)
    let airbrush = Airbrush(radius: 8, density: 30)
    var covered = 0
    for _ in 0..<60 {
        let before = bitmap
        let area = airbrush.spray(.color(seeThrough), at: point(20, 20), on: &bitmap, using: &random)
        #expect(onlyChanged(area, from: before, to: bitmap))
    }
    for y in 0..<41 {
        for x in 0..<41 where bitmap[x, y].a > 0 {
            covered += 1
            #expect((x - 20) * (x - 20) + (y - 20) * (y - 20) <= 64)
        }
    }
    #expect(covered > 190, "1,800 dots nearly cover a circle of about 200 pixels")
    #expect(bitmap[20, 20].a == 0 || bitmap[20, 20].a >= 128)
    #expect((12...28).contains { bitmap[$0, 20].a > 200 }, "paint builds up")
}

@Test func theThinnestAirbrushStillSprays() {
    var bitmap = Bitmap(width: 9, height: 9)
    #expect(!Airbrush(width: 1).spray(.color(red), at: point(4, 4), on: &bitmap).isEmpty)
}

// MARK: Fill

/// A bitmap from text: `#` is white and anything else is clear.
private func bitmap(_ rows: [String]) -> Bitmap {
    var result = Bitmap(width: rows[0].count, height: rows.count)
    for (y, row) in rows.enumerated() {
        for (x, c) in row.enumerated() where c == "#" { result[x, y] = .white }
    }
    return result
}

@Test func fillStopsAtBordersAndCorners() {
    var maze = bitmap([
        "..#..",
        ".#.#.",
        "#...#",
        ".#.#.",
        "..#..",
    ])
    let area = maze.floodFill(from: point(2, 2), with: .color(red))
    #expect(area == PixelRect(x: 1, y: 1, width: 3, height: 3))
    var count = 0
    for y in 0..<5 { for x in 0..<5 where maze[x, y] == red { count += 1 } }
    #expect(count == 5, "a plus shape, without leaking through the corners")
}

@Test func fillReachesAroundCorners() {
    var spiral = bitmap([
        "#######",
        "#.....#",
        "#.###.#",
        "#.#...#",
        "#.#####",
        "#......",
    ])
    spiral.floodFill(from: point(3, 3), with: .color(red))
    #expect(spiral[6, 5] == red && spiral[1, 1] == red && spiral[0, 0] == .white)
}

@Test func fillTolerance() {
    func ramp() -> Bitmap {
        var bitmap = Bitmap(width: 5, height: 1)
        for x in 0..<5 { bitmap[x, 0] = Pixel(red: UInt8(100 + x * 10), green: 0, blue: 0) }
        return bitmap
    }
    for (tolerance, width) in [(0, 1), (9, 1), (10, 2), (25, 3), (255, 5)] {
        var bitmap = ramp()
        // Compared with the starting pixel, so it doesn't creep along the ramp.
        #expect(bitmap.floodFill(from: point(0, 0), with: .color(blue), tolerance: tolerance).width == width)
    }
}

@Test func fillReplacesPixels() {
    var replaced = Bitmap(width: 2, height: 1, fill: .white)
    replaced.floodFill(from: point(0, 0), with: .color(seeThrough))
    #expect(replaced[1, 0] == seeThrough)
    replaced.floodFill(from: point(0, 0), with: .erase)
    #expect(replaced[1, 0] == .clear)

    var locked = Bitmap(width: 2, height: 1, fill: Pixel(red: 0, green: 0, blue: 255, alpha: 128))
    locked.floodFill(from: point(0, 0), with: Paint(.color(red), preservesAlpha: true))
    #expect(locked[1, 0] == seeThrough)
    #expect(locked.floodFill(from: point(9, 9), with: .color(red)).isEmpty)
}

// MARK: Constraints

@Test func shiftSnapsLines() {
    let start = point(10, 10)
    #expect(point(20, 12).snappedToLine(from: start) == point(20, 10))
    #expect(point(9, 0).snappedToLine(from: start) == point(10, 0))
    #expect(point(20, 3).snappedToLine(from: start) == point(17, 3))
    #expect(start.snappedToLine(from: start) == start)
}

@Test func shiftSnapsToSquares() {
    let start = point(10, 10)
    #expect(point(20, 13).snappedToSquare(from: start) == point(13, 13))
    #expect(point(2, 14).snappedToSquare(from: start) == point(6, 14))
    #expect(point(20, 10).snappedToSquare(from: start) == start)
}

// MARK: Documents

@Test func drawingRespectsHiddenAndLockedLayers() {
    var doc = PaintDocument(size: PixelSize(width: 4, height: 4))
    let id = doc.activeLayerID
    doc.update(id) { $0.transform.x = 1 }
    let dot = Shape.rectangle(from: point(0, 0), to: point(0, 0))
    #expect(doc.draw { $0.draw(dot, fill: .color(red)) } == PixelRect(x: 1, y: 0, width: 1, height: 1))
    #expect(doc.activeLayer.bitmap[0, 0] == red)
    let before = doc.activeLayer.bitmap
    doc.update(id) { $0.isLocked = true }
    #expect(doc.draw { $0.floodFill(from: point(2, 2), with: .color(blue)) } == nil)
    doc.update(id) { $0.isLocked = false; $0.isVisible = false }
    #expect(doc.draw { $0.floodFill(from: point(2, 2), with: .color(blue)) } == nil)
    #expect(doc.activeLayer.bitmap == before)
}

@Test func pickingColors() {
    let size = PixelSize(width: 3, height: 3)
    var doc = PaintDocument(size: size)
    doc.add(Layer(
        name: "A", content: .raster(Bitmap(size: size, fill: seeThrough)),
        transform: LayerTransform(x: 1), opacity: 0.5))
    let flat = Compositor.flatten(doc)
    #expect(doc.color(at: point(1, 1), from: .allLayers) == flat[1, 1])
    #expect(doc.color(at: point(0, 1), from: .allLayers) == .white)
    #expect(doc.color(at: point(1, 1), from: .activeLayer) == seeThrough, "ignores the layer's opacity")
    #expect(doc.color(at: point(0, 1), from: .activeLayer) == .clear)
    #expect(doc.color(at: point(3, 0), from: .allLayers) == nil)
}

// MARK: Selections

@Test func croppingAndStamping() throws {
    var bitmap = Bitmap(width: 4, height: 3, fill: .white)
    bitmap[2, 1] = red
    let part = try #require(bitmap.cropped(to: PixelRect(x: 2, y: 1, width: 9, height: 9)))
    #expect(part.size == PixelSize(width: 2, height: 2) && part[0, 0] == red)
    #expect(bitmap.cropped(to: PixelRect(x: 4, y: 0, width: 1, height: 1)) == nil)

    var target = Bitmap(width: 4, height: 3)
    #expect(target.stamp(part, at: point(-1, 2)) == PixelRect(x: 0, y: 2, width: 1, height: 1))
    #expect(target[0, 2] == .white && target[1, 2] == .clear)
    #expect(target.stamp(part.removing(.white), at: point(1, 0)) == PixelRect(x: 1, y: 0, width: 2, height: 2))
    #expect(target[1, 0] == red && target[2, 0] == .clear)
}

@Test func visibleBoundsSkipTransparentEdges() {
    var bitmap = Bitmap(width: 9, height: 7)
    #expect(bitmap.visibleBounds == nil)
    bitmap[2, 5] = red
    bitmap[6, 3] = seeThrough
    #expect(bitmap.visibleBounds == PixelRect(x: 2, y: 3, width: 5, height: 3))
}

@Test func layerCornersMatchPixelPositions() {
    let layer = Layer(
        name: "A", content: .raster(Bitmap(width: 10, height: 6)),
        transform: LayerTransform(x: 3, y: 4, scaleX: 2, scaleY: -1.5, rotation: 0.4))
    let corners = layer.canvasCorners(of: PixelRect(x: 2, y: 1, width: 1, height: 1))
    let middle = CGPoint(x: (corners[0].x + corners[2].x) / 2, y: (corners[0].y + corners[2].y) / 2)
    #expect(layer.pixel(at: middle) == point(2, 1))
}

@Test func openStepsAreNotSettled() {
    var editor = DocumentEditor(PaintDocument(size: PixelSize(width: 2, height: 2)))
    let before = editor.document
    editor.beginStep("Curve")
    editor.modify { $0.draw { $0.floodFill(from: point(0, 0), with: .color(red)) } }
    #expect(editor.settledDocument == before)
    editor.endStep()
    #expect(editor.settledDocument == editor.document && editor.document != before)
}

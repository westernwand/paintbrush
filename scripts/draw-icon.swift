// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

// Draws the app icon, a hand painting in the style of early Mac icons, and saves it as
// App/Support/AppIcon.icns. Run it from the repository folder after changing the icon:
//   swift scripts/draw-icon.swift

import AppKit

typealias Point = CGPoint

let gridSize = 42
let black: UInt32 = 0x111111, white: UInt32 = 0xffffff, blue: UInt32 = 0x3f7df0
let paintColors: [UInt32] = [0x7a4be0, 0x2f7df6, 0x18b8a6, 0xffc23d, 0xff7a2f, 0xf0385b]

// "#" is black, "W" is white, and "." leaves what is there. It runs off the right edge.
let hand = [
    "...........#####........",
    ".........##WWWWW##......",
    ".......##WWWWWWWWW###...",
    ".....##WWWWWWWWWWWWW#...",
    "...##WWWWW#WWWWWWWWW#...",
    "..#WWWWW##WWWWWWWWWW#...",
    "..#WWW##WWWWWWWWWWWW#...",
    "...###WWWWWW#WWWWWWW#...",
    "..#WWWWWWWW#WWWWWWWW#...",
    ".#WWWWWWW##WWWWWWWWW#...",
    "..#######WWWWWWWWWWW#...",
    "....#WWWWWW#WWWWWWWW#...",
    "....#WWWWW#WWWWWWW###...",
    ".....#####WWWWWW##......",
    "......#WWWWW####........",
    ".......#####............",
]

// MARK: The grid of pixels, with the origin at the top left

var pixels = [UInt32](repeating: blue, count: gridSize * gridSize)

func set(_ x: Int, _ y: Int, _ color: UInt32) {
    if (0..<gridSize).contains(x), (0..<gridSize).contains(y) { pixels[y * gridSize + x] = color }
}

/// Fills the pixels whose centers are inside a shape, optionally with a black outline.
func fill(outline: Bool, color: (Point) -> UInt32, inside: (Point) -> Bool) {
    func isInside(_ x: Int, _ y: Int) -> Bool { inside(Point(x: Double(x) + 0.5, y: Double(y) + 0.5)) }
    for y in 0..<gridSize {
        for x in 0..<gridSize where isInside(x, y) {
            let isEdge = !(isInside(x - 1, y) && isInside(x + 1, y) && isInside(x, y - 1) && isInside(x, y + 1))
            set(x, y, outline && isEdge ? black : color(Point(x: Double(x) + 0.5, y: Double(y) + 0.5)))
        }
    }
}

/// How far a point is from a chain of lines, and how far along the chain, from 0 to 1.
func nearest(_ p: Point, on chain: [Point]) -> (distance: CGFloat, position: CGFloat) {
    var best: (distance: CGFloat, position: CGFloat) = (.infinity, 0)
    for k in 1..<chain.count {
        let a = chain[k - 1], b = chain[k]
        let dx = b.x - a.x, dy = b.y - a.y
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy), 0), 1)
        let distance = hypot(p.x - a.x - dx * t, p.y - a.y - dy * t)
        if distance < best.distance { best = (distance, (CGFloat(k - 1) + t) / CGFloat(chain.count - 1)) }
    }
    return best
}

// The page.
fill(outline: true, color: { _ in white }, inside: { abs($0.x - 21) + abs($0.y - 21) <= 19.5 })

// The paint.
let wave = [
    Point(x: 7, y: 21), Point(x: 9, y: 18.5), Point(x: 12, y: 19),
    Point(x: 14, y: 23), Point(x: 16, y: 27), Point(x: 19, y: 26.5),
]
fill(
    outline: false,
    color: { paintColors[min(Int(nearest($0, on: wave).position * 6), 5)] },
    inside: { nearest($0, on: wave).distance <= 1.8 })

// The brush: bristles, metal and handle.
let brush = [Point(x: 19, y: 25), Point(x: 39, y: 5)]
let length = hypot(20.0, 20.0)
fill(
    outline: true,
    color: {
        let along = nearest($0, on: brush).position * length
        return along < 6 ? 0xf0385b : along < 8.5 ? 0xd5dbe2 : 0xf29a3f
    },
    inside: {
        let (distance, position) = nearest($0, on: brush)
        let along = position * length
        return distance <= (along < 6 ? 0.7 + min(along, 4) * 0.42 : along < 8.5 ? 2.1 : 1.9)
    })

for (row, line) in hand.enumerated() {
    for (column, character) in line.enumerated() where character != "." {
        set(24 + column, 13 + row, character == "#" ? black : white)
    }
}

// MARK: The icon

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [16, 8, 0].map { CGFloat(hex >> $0 & 255) / 255 } + [alpha])!
}

func image(_ size: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    draw(context)
    return context.makeImage()!
}

// The shape of macOS icons: 824 of 1024 points wide, with smoothly rounded corners.
let tile = CGMutablePath()
tile.addLines(between: (0..<720).map { step in
    let angle = Double(step) / 360 * .pi
    func side(_ v: Double) -> Double { 512 + 412 * copysign(pow(abs(v), 0.4), v) }
    return Point(x: side(cos(angle)), y: side(sin(angle)))
})
tile.closeSubpath()

let icon = image(1024) { context in
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0, alpha: 0.3))
    context.addPath(tile)
    context.setFillColor(color(white))
    context.fillPath()
    context.restoreGState()

    context.addPath(tile)
    context.clip()
    context.setShouldAntialias(false)
    for y in 0..<gridSize {
        for x in 0..<gridSize {
            context.setFillColor(color(pixels[y * gridSize + x]))
            context.fill(CGRect(x: 92 + x * 20, y: 912 - y * 20, width: 20, height: 20))
        }
    }
    context.setShouldAntialias(true)
    context.addPath(tile)
    context.setStrokeColor(color(0x8a96a8, alpha: 0.45))
    context.setLineWidth(6)
    context.strokePath()
}

let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
// No smaller sizes: macOS doesn't recognize the tile's shape in them, and shrinks the icon
// into a gray frame. It scales these down well instead.
for size in [128, 256, 512] {
    for scale in [1, 2] {
        let sized = image(size * scale) { $0.draw(icon, in: CGRect(x: 0, y: 0, width: size * scale, height: size * scale)) }
        let png = NSBitmapImageRep(cgImage: sized).representation(using: .png, properties: [:])!
        try png.write(to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["--convert", "icns", folder.path, "--output", "App/Support/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Saved App/Support/AppIcon.icns" : "iconutil failed")

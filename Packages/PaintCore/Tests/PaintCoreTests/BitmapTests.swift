// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing
@testable import PaintCore

@Test func multiply255IsExactlyRounded() {
    for a in 0...255 {
        for b in 0...255 {
            let expected = UInt32((Double(a * b) / 255).rounded())
            if multiply255(UInt32(a), UInt32(b)) != expected {
                Issue.record("\(a) * \(b)")
            }
        }
    }
}

@Test func pixelsArePremultiplied() {
    let p = Pixel(red: 255, green: 100, blue: 0, alpha: 128)
    #expect([p.r, p.g, p.b, p.a] == [128, 50, 0, 128])
    let limited = Pixel(premultipliedRed: 200, green: 10, blue: 0, alpha: 100)
    #expect(limited.r == 100)
}

@Test func rectanglesIntersectAndJoin() {
    let a = PixelRect(x: 0, y: 0, width: 4, height: 4)
    let b = PixelRect(x: 2, y: -1, width: 5, height: 3)
    #expect(a.intersection(b) == PixelRect(x: 2, y: 0, width: 2, height: 2))
    #expect(a.union(b) == PixelRect(x: 0, y: -1, width: 7, height: 5))
    #expect(a.intersection(PixelRect(x: 4, y: 0, width: 2, height: 2)).isEmpty)
    #expect(a.union(.empty) == a)
}

@Test func fillIsClippedAndCopiesAreIndependent() {
    let original = Bitmap(width: 3, height: 3)
    var copy = original
    copy.fill(PixelRect(x: 2, y: -5, width: 10, height: 6), with: .black)
    #expect(copy[2, 0] == .black)
    #expect(copy[1, 0] == .clear)
    #expect(copy[2, 1] == .clear)
    #expect(original[2, 0] == .clear)
}

@Test func coreGraphicsDrawsFromTheTopLeft() {
    var bitmap = Bitmap(width: 4, height: 3)
    bitmap.draw {
        $0.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        $0.fill(CGRect(x: 1, y: 0, width: 2, height: 1))
    }
    var expected = Bitmap(width: 4, height: 3)
    expected.fill(PixelRect(x: 1, y: 0, width: 2, height: 1), with: Pixel(red: 255, green: 0, blue: 0))
    #expect(bitmap == expected)
}

@Test func imagesKeepTheirPixelsWhenTheBitmapChanges() {
    var bitmap: Bitmap? = Bitmap(width: 2, height: 2, fill: .black)
    let image = bitmap!.makeImage()
    bitmap!.fill(bitmap!.bounds, with: .white)
    #expect(bitmap![0, 0] == .white)
    bitmap = nil
    var copy = Bitmap(width: 2, height: 2)
    copy.draw { $0.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 2)) }
    #expect(copy == Bitmap(width: 2, height: 2, fill: .black))
}

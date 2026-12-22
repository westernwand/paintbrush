// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// One sRGB pixel with 8 bits per channel and premultiplied alpha:
/// `r`, `g` and `b` are never greater than `a`.
public struct Pixel: Hashable, Sendable {
    public private(set) var r: UInt8
    public private(set) var g: UInt8
    public private(set) var b: UInt8
    public private(set) var a: UInt8

    public static let clear = Pixel(red: 0, green: 0, blue: 0, alpha: 0)
    public static let black = Pixel(red: 0, green: 0, blue: 0)
    public static let white = Pixel(red: 255, green: 255, blue: 255)

    /// Creates a pixel from ordinary (not premultiplied) components.
    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        r = UInt8(multiply255(UInt32(red), UInt32(alpha)))
        g = UInt8(multiply255(UInt32(green), UInt32(alpha)))
        b = UInt8(multiply255(UInt32(blue), UInt32(alpha)))
        a = alpha
    }

    /// Creates a pixel from premultiplied components, limiting each colour to `a`.
    @inline(__always)
    public init(premultipliedRed r: UInt8, green g: UInt8, blue b: UInt8, alpha a: UInt8) {
        self.r = min(r, a)
        self.g = min(g, a)
        self.b = min(b, a)
        self.a = a
    }
}

/// `a * b / 255`, rounded to nearest. Exact for inputs in 0...255.
@inline(__always)
func multiply255(_ a: UInt32, _ b: UInt32) -> UInt32 {
    let t = a &* b &+ 128
    return (t &+ (t >> 8)) >> 8
}

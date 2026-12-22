// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// What a tool puts on a layer.
public struct Paint: Hashable, Sendable {
    public enum Effect: Hashable, Sendable {
        case color(Pixel)
        /// Makes pixels transparent.
        case erase
    }

    public var effect: Effect
    /// Leaves every pixel as transparent or solid as it already was. Colours only
    /// land where there is something to paint on, and erasing does nothing.
    public var preservesAlpha: Bool

    public init(_ effect: Effect, preservesAlpha: Bool = false) {
        self.effect = effect
        self.preservesAlpha = preservesAlpha
    }

    public static func color(_ pixel: Pixel) -> Paint { Paint(.color(pixel)) }
    public static let erase = Paint(.erase)

    /// False if painting can't change anything.
    var hasEffect: Bool {
        switch effect {
        case .color(let pixel): pixel.a > 0
        case .erase: !preservesAlpha
        }
    }

    /// The colour to draw with. Erasing uses solid black, which only acts as a mask.
    var cgColor: CGColor {
        switch effect {
        case .color(let pixel): pixel.cgColor
        case .erase: Pixel.black.cgColor
        }
    }

    var cgBlendMode: CGBlendMode {
        switch effect {
        case .color: preservesAlpha ? .sourceAtop : .normal
        case .erase: .destinationOut
        }
    }
}

extension Pixel {
    /// The ordinary (not premultiplied) components.
    public var components: (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        guard a > 0 else { return (0, 0, 0, 0) }
        let alpha = Int(a)
        func plain(_ c: UInt8) -> UInt8 { UInt8((Int(c) * 255 + alpha / 2) / alpha) }
        return (plain(r), plain(g), plain(b), a)
    }

    var cgColor: CGColor {
        guard a > 0 else { return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) }
        let alpha = CGFloat(a)
        return CGColor(
            srgbRed: CGFloat(r) / alpha, green: CGFloat(g) / alpha, blue: CGFloat(b) / alpha,
            alpha: alpha / 255)
    }
}

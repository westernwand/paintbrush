// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// How a layer's colours combine with the layers below it.
///
/// Each mode has an equivalent in the OpenRaster format. The formulas are those
/// in the W3C "Compositing and Blending" specification.
public enum BlendMode: String, CaseIterable, Sendable {
    case normal
    case multiply
    case screen
    case overlay
    case darken
    case lighten
    case colorDodge
    case colorBurn
    case hardLight
    case softLight
    case difference

    /// Blends one channel. Inputs are ordinary (not premultiplied) values in 0...1.
    @inline(__always)
    func blend(backdrop b: Float, source s: Float) -> Float {
        switch self {
        case .normal: s
        case .multiply: b * s
        case .screen: b + s - b * s
        case .overlay: Self.hardLight(b: s, s: b)
        case .darken: min(b, s)
        case .lighten: max(b, s)
        case .colorDodge: b <= 0 ? 0 : (s >= 1 ? 1 : min(1, b / (1 - s)))
        case .colorBurn: b >= 1 ? 1 : (s <= 0 ? 0 : 1 - min(1, (1 - b) / s))
        case .hardLight: Self.hardLight(b: b, s: s)
        case .softLight: Self.softLight(b: b, s: s)
        case .difference: abs(b - s)
        }
    }

    @inline(__always)
    private static func hardLight(b: Float, s: Float) -> Float {
        s <= 0.5 ? b * 2 * s : b + (2 * s - 1) - b * (2 * s - 1)
    }

    @inline(__always)
    private static func softLight(b: Float, s: Float) -> Float {
        if s <= 0.5 { return b - (1 - 2 * s) * b * (1 - b) }
        let d = b <= 0.25 ? ((16 * b - 12) * b + 4) * b : b.squareRoot()
        return b + (2 * s - 1) * (d - b)
    }
}

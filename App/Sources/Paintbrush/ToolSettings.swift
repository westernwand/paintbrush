// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore

/// The tools that work so far. Milestone 3 adds the rest.
enum Tool: CaseIterable {
    case brush, eraser

    var name: String {
        switch self {
        case .brush: "Brush"
        case .eraser: "Eraser"
        }
    }

    var symbolName: String {
        switch self {
        case .brush: "paintbrush.pointed"
        case .eraser: "eraser"
        }
    }
}

/// The chosen tool, colours and line width, shared by every window.
@Observable
final class ToolSettings {
    static let shared = ToolSettings()

    static let widths = 1...50

    var tool = Tool.brush
    var foreground = Pixel.black
    var background = Pixel.white
    var width = 5 {
        didSet {
            let limited = min(max(width, Self.widths.lowerBound), Self.widths.upperBound)
            if width != limited { width = limited }
        }
    }

    /// What the current tool puts on the canvas.
    var paint: Paint {
        switch tool {
        case .brush: .color(foreground)
        case .eraser: .erase
        }
    }
}

extension Pixel {
    init(_ color: NSColor) {
        guard let color = color.usingColorSpace(.sRGB) else {
            self = .black
            return
        }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(
            red: byte(color.redComponent), green: byte(color.greenComponent),
            blue: byte(color.blueComponent), alpha: byte(color.alphaComponent))
    }

    var color: NSColor {
        let c = components
        return NSColor(
            srgbRed: CGFloat(c.red) / 255, green: CGFloat(c.green) / 255, blue: CGFloat(c.blue) / 255,
            alpha: CGFloat(c.alpha) / 255)
    }
}

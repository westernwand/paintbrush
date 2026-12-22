// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore

/// The chosen tool, colours and options, shared by every window.
@Observable
final class ToolSettings {
    static let shared = ToolSettings()

    static let widths = 1...50
    static let toolWillChange = Notification.Name("ToolSettings.toolWillChange")

    var tool = Tool.brush {
        willSet {
            // Lets each canvas finish what the old tool was doing.
            if newValue != tool { NotificationCenter.default.post(name: Self.toolWillChange, object: self) }
        }
    }
    var foreground = Pixel.black
    var background = Pixel.white
    var width = 5 {
        didSet {
            let limited = min(max(width, Self.widths.lowerBound), Self.widths.upperBound)
            if width != limited { width = limited }
        }
    }
    var fillStyle = FillStyle.outline
    /// How many bends a curve has, 1 or 2.
    var curveBends = 2
    /// How different a colour can be and still be filled, from 0 to 255.
    var tolerance = 0
    /// How Free Transform picks colours when it scales or rotates.
    var resampling = Resampling.smooth
    /// Where the eyedropper looks.
    var colorSource = ColorSource.allLayers
    /// Leaves out the background colour when moving or pasting a selection.
    var selectionOmitsBackground = false

    func swapColors() {
        (foreground, background) = (background, foreground)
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

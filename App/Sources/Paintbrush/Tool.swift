// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The tools in the palette, in the order they appear.
enum Tool: String, CaseIterable, Identifiable {
    case selection, brush, eraser, airbrush, fill, eyedropper
    case line, curve, rectangle, roundedRectangle, ellipse, text, zoom

    var id: Self { self }

    var name: String {
        switch self {
        case .selection: "Selection"
        case .brush: "Brush"
        case .eraser: "Eraser"
        case .airbrush: "Airbrush"
        case .fill: "Fill"
        case .eyedropper: "Eyedropper"
        case .line: "Line"
        case .curve: "Curve"
        case .rectangle: "Rectangle"
        case .roundedRectangle: "Rounded Rectangle"
        case .ellipse: "Ellipse"
        case .text: "Text"
        case .zoom: "Zoom"
        }
    }

    var symbolName: String {
        switch self {
        case .selection: "rectangle.dashed"
        case .brush: "paintbrush.pointed"
        case .eraser: "eraser"
        case .airbrush: "aqi.medium"
        case .fill: "drop.fill"
        case .eyedropper: "eyedropper"
        case .line: "line.diagonal"
        case .curve: "point.topleft.down.to.point.bottomright.curvepath"
        case .rectangle: "square"
        case .roundedRectangle: "app"
        case .ellipse: "circle"
        case .text: "textformat"
        case .zoom: "magnifyingglass"
        }
    }

    /// The key that chooses the tool while the canvas is active.
    var key: Character {
        switch self {
        case .selection: "s"
        case .brush: "b"
        case .eraser: "e"
        case .airbrush: "a"
        case .fill: "f"
        case .eyedropper: "i"
        case .line: "l"
        case .curve: "c"
        case .rectangle: "r"
        case .roundedRectangle: "u"
        case .ellipse: "o"
        case .text: "t"
        case .zoom: "z"
        }
    }

    var usesWidth: Bool {
        switch self {
        case .brush, .eraser, .airbrush, .line, .curve, .rectangle, .roundedRectangle, .ellipse: true
        case .selection, .fill, .eyedropper, .text, .zoom: false
        }
    }

    var usesFillStyle: Bool { self == .rectangle || self == .roundedRectangle || self == .ellipse }

    var cursor: NSCursor {
        switch self {
        case .text: .iBeam
        case .zoom: .zoomIn
        default: .crosshair
        }
    }
}

/// How shapes are drawn.
enum FillStyle: String, CaseIterable, Identifiable {
    case outline = "Outline"
    case fill = "Fill"
    case both = "Both"

    var id: Self { self }
}

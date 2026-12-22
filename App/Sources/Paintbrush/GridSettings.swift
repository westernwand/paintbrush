// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore

/// The grid over the canvas, the same in every window and remembered for next time.
@Observable
final class GridSettings {
    static let shared = GridSettings(defaults: .standard)

    static let didChange = Notification.Name("GridSettings.didChange")
    static let spacings = 1...500
    static let defaultColor = Pixel(red: 128, green: 128, blue: 128, alpha: 153)
    /// Lines that would be closer together than this many points aren't drawn.
    static let smallestGap: CGFloat = 6

    var isShown: Bool { didSet { changed() } }
    /// The distance between lines, in pixels.
    var spacing: Int {
        didSet {
            let limited = min(max(spacing, Self.spacings.lowerBound), Self.spacings.upperBound)
            if spacing != limited { spacing = limited } else { changed() }
        }
    }
    var color: Pixel { didSet { changed() } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isShown = defaults.bool(forKey: "ShowPixelGrid")
        let savedSpacing = defaults.integer(forKey: "GridSpacing")
        spacing = Self.spacings.contains(savedSpacing) ? savedSpacing : 1
        let parts = (defaults.array(forKey: "GridColor") as? [Int] ?? []).compactMap(UInt8.init(exactly:))
        color = parts.count == 4
            ? Pixel(red: parts[0], green: parts[1], blue: parts[2], alpha: parts[3]) : Self.defaultColor
    }

    /// Whether the lines are far enough apart to draw at a zoom level.
    func isVisible(at zoom: CGFloat) -> Bool {
        isShown && CGFloat(spacing) * zoom >= Self.smallestGap
    }

    func reset() {
        spacing = 1
        color = Self.defaultColor
    }

    private func changed() {
        defaults.set(isShown, forKey: "ShowPixelGrid")
        defaults.set(spacing, forKey: "GridSpacing")
        let c = color.components
        defaults.set([c.red, c.green, c.blue, c.alpha].map(Int.init), forKey: "GridColor")
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

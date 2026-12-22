// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
@testable import Paintbrush

@Suite(.serialized)
struct SettingsTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "SettingsTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func theGridIsRemembered() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let grid = GridSettings(defaults: defaults)
        #expect(!grid.isShown && grid.spacing == 1 && grid.color == GridSettings.defaultColor)
        grid.isShown = true
        grid.spacing = 16
        grid.color = Pixel(red: 255, green: 0, blue: 0, alpha: 128)
        let again = GridSettings(defaults: defaults)
        #expect(again.isShown && again.spacing == 16 && again.color == grid.color)
        grid.spacing = 0
        #expect(grid.spacing == 1 && GridSettings(defaults: defaults).spacing == 1)
        grid.reset()
        #expect(grid.isShown && grid.color == GridSettings.defaultColor)
    }

    @Test func theGridNeedsRoom() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let grid = GridSettings(defaults: defaults)
        #expect(!grid.isVisible(at: 32), "turned off")
        grid.isShown = true
        #expect(grid.isVisible(at: 6) && !grid.isVisible(at: 4))
        grid.spacing = 10
        #expect(grid.isVisible(at: 1) && !grid.isVisible(at: 0.5))
    }

    @Test func gridLinesFollowTheSpacing() throws {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let grid = GridSettings(defaults: defaults)
        grid.color = red
        grid.spacing = 10
        grid.isShown = true
        let canvas = CanvasView(document: makeDocument(), settings: makeSettings(), grid: grid)
        let picture = try #require(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: picture)
        let scale = CGFloat(picture.pixelsWide) / canvas.bounds.width
        func isLine(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let color = picture.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)
            return (color?.greenComponent ?? 1) < 0.9
        }
        for x in stride(from: 0, to: 40, by: 10) { #expect(isLine(CGFloat(x), 5), "line at \(x)") }
        #expect(isLine(5, 20) && !isLine(5, 5) && !isLine(15, 25))
    }

    @Test func windowsCanFillTheScreen() {
        let controller = DocumentWindowController(document: makeDocument(), settings: makeSettings())
        #expect(controller.window!.styleMask.contains(.resizable))
        #expect(!controller.window!.collectionBehavior.contains(.fullScreenNone))
        controller.canvas.tools.selectAll()
        #expect(controller.canvas.accessibilityValue() as? String == "40 by 30 pixels, 40 by 30 selected")
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore
import SwiftUI

/// What the user chose in the export window. Remembered for next time.
@Observable
final class ExportOptions {
    var format = ExportFormat.png { didSet { onFormatChange?() } }
    /// From 0 to 1, for JPEG and HEIC.
    var quality = 0.9
    var keepsTransparency = true
    /// What goes behind see-through pixels when transparency isn't kept.
    var fillsWithBackground = false

    @ObservationIgnored var onFormatChange: (() -> Void)?

    init() {}

    init(defaults: UserDefaults) {
        if let name = defaults.string(forKey: "ExportFormat"), let saved = ExportFormat(rawValue: name) {
            format = saved
        }
        if let saved = defaults.object(forKey: "ExportQuality") as? Double, (0...1).contains(saved) {
            quality = saved
        }
        if let saved = defaults.object(forKey: "ExportTransparency") as? Bool { keepsTransparency = saved }
        fillsWithBackground = defaults.bool(forKey: "ExportFillsWithBackground")
    }

    func save(to defaults: UserDefaults) {
        defaults.set(format.rawValue, forKey: "ExportFormat")
        defaults.set(quality, forKey: "ExportQuality")
        defaults.set(keepsTransparency, forKey: "ExportTransparency")
        defaults.set(fillsWithBackground, forKey: "ExportFillsWithBackground")
    }

    /// Whether see-through pixels are about to be filled.
    var removesTransparency: Bool {
        guard let image = format.imageFormat else { return false }
        return !image.supportsAlpha || !keepsTransparency
    }

    func data(for document: PaintDocument, background: Pixel) throws -> Data {
        guard let image = format.imageFormat else { return try OpenRasterFile.write(document) }
        let c = background.components
        let fill = fillsWithBackground ? Pixel(red: c.red, green: c.green, blue: c.blue) : .white
        return try ImageFile.encode(
            Compositor.flatten(document), as: image, quality: quality,
            background: removesTransparency ? fill : nil)
    }
}

/// The options below the file list in the export window.
struct ExportOptionsView: View {
    @Bindable var options: ExportOptions
    let layerCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Form {
                Picker("Format:", selection: $options.format) {
                    ForEach(ExportFormat.allCases) { Text($0.name).tag($0) }
                }
                .frame(width: 220)
                if let image = options.format.imageFormat {
                    if image.isLossy {
                        LabeledContent("Quality:") {
                            HStack {
                                Slider(value: $options.quality, in: 0...1) { Text("Quality") }
                                    .labelsHidden()
                                    .frame(width: 180)
                                Text(options.quality.formatted(.percent.precision(.fractionLength(0))))
                                    .monospacedDigit()
                            }
                        }
                    }
                    if image.supportsAlpha {
                        Toggle("Keep transparency", isOn: $options.keepsTransparency)
                    }
                    if options.removesTransparency {
                        Picker("See-through areas:", selection: $options.fillsWithBackground) {
                            Text("White").tag(false)
                            Text("Background Color").tag(true)
                        }
                        .frame(width: 300)
                    }
                }
            }
            if let note {
                Label(note, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 440, height: 200, alignment: .top)
    }

    private var note: String? {
        if options.format.imageFormat == nil { return "Keeps the layers, for other paint apps." }
        if layerCount > 1 {
            return "The \(layerCount) layers will be combined in the exported file. Your project keeps them."
        }
        return nil
    }
}

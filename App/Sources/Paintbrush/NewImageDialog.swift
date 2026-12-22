// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore
import SwiftUI

/// Asks for the size and background of a new image.
struct NewImageDialog: View {
    enum Background: String, CaseIterable, Identifiable {
        case white = "White"
        case color = "Background Color"
        case transparent = "Transparent"

        var id: Self { self }
    }

    /// The choices, which are remembered for next time.
    struct Choices: Equatable {
        var width = 800
        var height = 600
        var background = Background.white

        static func load(from defaults: UserDefaults = .standard) -> Choices {
            var choices = Choices()
            let width = defaults.integer(forKey: "NewImageWidth")
            let height = defaults.integer(forKey: "NewImageHeight")
            if PixelSize(width: width, height: height).isSupported {
                (choices.width, choices.height) = (width, height)
            }
            if let name = defaults.string(forKey: "NewImageBackground"), let saved = Background(rawValue: name) {
                choices.background = saved
            }
            return choices
        }

        func save(to defaults: UserDefaults = .standard) {
            defaults.set(width, forKey: "NewImageWidth")
            defaults.set(height, forKey: "NewImageHeight")
            defaults.set(background.rawValue, forKey: "NewImageBackground")
        }

        var size: PixelSize { PixelSize(width: width, height: height) }

        func document(backgroundColor: Pixel) -> PaintDocument {
            let fill: Pixel = switch background {
            case .white: .white
            case .color: backgroundColor
            case .transparent: .clear
            }
            return PaintDocument(size: size, background: fill)
        }
    }

    // Not @State: that needs a macro plugin that only comes with Xcode.
    @Observable
    final class Model {
        var choices: Choices
        var color: Color
        /// The size of the copied image, if there is one.
        let clipboardSize: PixelSize?

        init(choices: Choices, color: Color, clipboardSize: PixelSize? = nil) {
            self.choices = choices
            self.color = color
            self.clipboardSize = clipboardSize
        }

        static let presets = [(640, 480), (800, 600), (1024, 768), (1280, 1024), (1920, 1080)]
            .map { PixelSize(width: $0.0, height: $0.1) }

        /// The preset that matches the chosen size, or nil for a custom size.
        var preset: PixelSize? {
            get { Self.presets.contains(choices.size) || choices.size == clipboardSize ? choices.size : nil }
            set {
                guard let newValue else { return }
                (choices.width, choices.height) = (newValue.width, newValue.height)
            }
        }
    }

    @Bindable var model: Model
    /// Called with whether to create the image.
    let finish: (Bool) -> Void

    var body: some View {
        let choices = model.choices
        VStack(alignment: .leading, spacing: 16) {
            Form {
                Picker("Size:", selection: $model.preset) {
                    if let size = model.clipboardSize, !Model.presets.contains(size) {
                        Text("Clipboard: \(size.width) × \(size.height)").tag(PixelSize?.some(size))
                    }
                    ForEach(Model.presets, id: \.self) {
                        Text("\($0.width) × \($0.height)" + ($0 == model.clipboardSize ? " (Clipboard)" : ""))
                            .tag(PixelSize?.some($0))
                    }
                    Divider()
                    Text("Custom").tag(PixelSize?.none)
                }
                TextField("Width:", value: $model.choices.width, format: .number.grouping(.never))
                TextField("Height:", value: $model.choices.height, format: .number.grouping(.never))
                Picker("Background:", selection: $model.choices.background) {
                    ForEach(Background.allCases) { Text($0.rawValue).tag($0) }
                }
                if choices.background == .color {
                    ColorPicker("Color:", selection: $model.color)
                }
            }
            Text(choices.size.isSupported ? "Sizes are in pixels." : "Choose a size from 1 to 30,000 pixels, up to 268 megapixels.")
                .font(.callout)
                .foregroundStyle(choices.size.isSupported ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { finish(false) }
                    .keyboardShortcut(.cancelAction)
                Button("Create") { finish(true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!choices.size.isSupported)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    /// Shows the dialog. Returns nil if it is cancelled.
    static func run(settings: ToolSettings = .shared) -> PaintDocument? {
        let model = Model(
            choices: .load(), color: Color(nsColor: settings.background.color),
            clipboardSize: CanvasView.pixels(on: .general)?.size)
        let dialog = NewImageDialog(model: model) { create in
            NSApp.stopModal(withCode: create ? .OK : .cancel)
        }
        let hosting = NSHostingController(rootView: dialog)
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled]
        window.title = "New Image"
        window.isReleasedWhenClosed = false
        window.center()
        let response = NSApp.runModal(for: window)
        window.close()
        guard response == .OK, model.choices.size.isSupported else { return nil }
        model.choices.save()
        settings.background = Pixel(NSColor(model.color))
        return model.choices.document(backgroundColor: settings.background)
    }
}

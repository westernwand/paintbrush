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

        init(choices: Choices, color: Color) {
            self.choices = choices
            self.color = color
        }
    }

    @Bindable var model: Model
    /// Called with whether to create the image.
    let finish: (Bool) -> Void

    var body: some View {
        let choices = model.choices
        VStack(alignment: .leading, spacing: 16) {
            Form {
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
        let model = Model(choices: .load(), color: Color(nsColor: settings.background.color))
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

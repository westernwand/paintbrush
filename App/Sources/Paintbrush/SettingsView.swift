// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import SwiftUI

/// The Settings window's contents.
struct SettingsView: View {
    @Bindable var grid: GridSettings

    var body: some View {
        Form {
            Section {
                Toggle("Show grid", isOn: $grid.isShown)
                LabeledContent("Spacing") {
                    HStack(spacing: 6) {
                        TextField("Grid spacing", value: $grid.spacing, format: .number.grouping(.never))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 56)
                        Stepper("Grid spacing", value: $grid.spacing, in: GridSettings.spacings)
                            .labelsHidden()
                        Text("pixels")
                    }
                }
                ColorPicker("Color", selection: Binding(
                    get: { Color(nsColor: grid.color.color) }, set: { grid.color = Pixel(NSColor($0)) }))
                    .accessibilityLabel("Grid color")
                Button("Use Defaults") { grid.reset() }
                    .disabled(grid.spacing == 1 && grid.color == GridSettings.defaultColor)
            } header: {
                Text("Grid")
            } footer: {
                Text("The grid isn’t part of the image. Lines that would be too close together appear when you zoom in.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func makeWindow(grid: GridSettings = .shared) -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(grid: grid))
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        window.setFrameAutosaveName("Settings")
        return window
    }
}

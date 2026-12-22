// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore
import SwiftUI

/// Asks for a new image size or canvas size.
struct ResizeDialog: View {
    enum Kind { case image, canvas }

    enum Unit: String, CaseIterable, Identifiable {
        case pixels, percent

        var id: Self { self }
    }

    enum NewSpace: String, CaseIterable, Identifiable {
        case transparent = "Transparent"
        case white = "White"
        case background = "Background Color"

        var id: Self { self }
    }

    @Observable
    final class Model {
        let kind: Kind
        let original: PixelSize
        private(set) var size: PixelSize
        var unit = Unit.pixels
        var keepsProportions: Bool
        var resampling = Resampling.smooth
        /// Where the old image goes on the new canvas: 0, 1 or 2 across and down.
        var anchor = (x: 1, y: 1)
        var newSpace = NewSpace.transparent

        init(kind: Kind, original: PixelSize) {
            self.kind = kind
            self.original = original
            size = original
            keepsProportions = kind == .image
        }

        /// In the chosen unit.
        var width: Double {
            get { value(size.width, of: original.width) }
            set {
                let ratio = ratio(newValue, of: original.width)
                size = PixelSize(
                    width: Self.pixels(ratio, of: original.width),
                    height: keepsProportions ? Self.pixels(ratio, of: original.height) : size.height)
            }
        }

        var height: Double {
            get { value(size.height, of: original.height) }
            set {
                let ratio = ratio(newValue, of: original.height)
                size = PixelSize(
                    width: keepsProportions ? Self.pixels(ratio, of: original.width) : size.width,
                    height: Self.pixels(ratio, of: original.height))
            }
        }

        private func value(_ pixels: Int, of whole: Int) -> Double {
            unit == .pixels ? Double(pixels) : Double(pixels) / Double(whole) * 100
        }

        private func ratio(_ value: Double, of whole: Int) -> Double {
            unit == .pixels ? value / Double(whole) : value / 100
        }

        private static func pixels(_ ratio: Double, of whole: Int) -> Int {
            // Limited so that a slip of the finger can't overflow.
            Int(min(max((ratio * Double(whole)).rounded(), 1), 1_000_000))
        }

        var canApply: Bool { size.isSupported && size != original }

        /// Where the old canvas's corner ends up on the new one.
        var offset: PixelPoint {
            func part(_ space: Int, _ anchor: Int) -> Int { Int((Double(space * anchor) / 2).rounded(.down)) }
            return PixelPoint(
                x: part(size.width - original.width, anchor.x), y: part(size.height - original.height, anchor.y))
        }

        func apply(to document: inout PaintDocument, background: Pixel) {
            switch kind {
            case .image:
                document.resizeImage(to: size, resampling: resampling)
            case .canvas:
                let fill: Pixel = switch newSpace {
                case .transparent: .clear
                case .white: .white
                case .background: background
                }
                document.resizeCanvas(to: size, offset: offset, fill: fill)
            }
        }
    }

    @Bindable var model: Model
    /// Called with whether to go ahead.
    let finish: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.kind == .image ? "Image Size" : "Canvas Size").font(.headline)
            Form {
                LabeledContent("Current:") { Text("\(model.original.width) × \(model.original.height) pixels") }
                TextField("Width:", value: $model.width, format: format)
                TextField("Height:", value: $model.height, format: format)
                Picker("Unit:", selection: $model.unit) {
                    ForEach(Unit.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Keep proportions", isOn: $model.keepsProportions)
                if model.kind == .image {
                    Picker("Scaling:", selection: $model.resampling) {
                        Text("Smooth").tag(Resampling.smooth)
                        Text("Hard Pixels").tag(Resampling.nearest)
                    }
                } else {
                    LabeledContent("Position:") { anchorGrid }
                    Picker("New space:", selection: $model.newSpace) {
                        ForEach(NewSpace.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }
            Text(note)
                .font(.callout)
                .foregroundStyle(model.size.isSupported ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { finish(false) }
                    .keyboardShortcut(.cancelAction)
                Button("Resize") { finish(true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.size.isSupported)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private var format: FloatingPointFormatStyle<Double> {
        .number.grouping(.never).precision(.fractionLength(model.unit == .pixels ? 0...0 : 0...1))
    }

    private var note: String {
        guard model.size.isSupported else {
            return "Choose a size from 1 to 30,000 pixels, up to 268 megapixels."
        }
        let size = "New size: \(model.size.width) × \(model.size.height) pixels."
        return model.kind == .image ? size + " All layers are scaled." : size + " Nothing is scaled."
    }

    private var anchorGrid: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            ForEach(0..<3) { y in
                GridRow {
                    ForEach(0..<3) { x in
                        let isChosen = model.anchor == (x, y)
                        Button {
                            model.anchor = (x, y)
                        } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            ["Top", "Middle", "Bottom"][y] + " " + ["left", "center", "right"][x])
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }
        }
        .help("Where the current image goes on the new canvas")
    }

    /// Shows the dialog on a window, and calls `apply` if the user goes ahead.
    static func show(_ model: Model, on window: NSWindow, apply: @escaping () -> Void) {
        var sheet: NSWindow?
        let dialog = ResizeDialog(model: model) { goAhead in
            // Finishes a number that is still being typed.
            sheet?.makeFirstResponder(nil)
            guard let shown = sheet, !goAhead || model.size.isSupported else { return }
            sheet = nil
            window.endSheet(shown)
            if goAhead { apply() }
        }
        let hosting = NSHostingController(rootView: dialog)
        hosting.sizingOptions = .preferredContentSize
        let new = NSWindow(contentViewController: hosting)
        new.isReleasedWhenClosed = false
        sheet = new
        window.beginSheet(new)
    }
}

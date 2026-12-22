// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import PaintCore
import SwiftUI

/// The tools, colours and options at the side of each window.
struct ToolPalette: View {
    static let width: CGFloat = 116

    @Bindable var settings: ToolSettings
    let tools: ToolController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(Tool.allCases) { toolButton($0) }
                }
                colors
                if tools.status.isTransforming { transformOptions } else { options }
            }
            .padding(10)
        }
        .scrollIndicators(.never)
        .frame(width: Self.width)
        .controlSize(.small)
        .onChange(of: settings.width) { tools.refreshPending() }
        .onChange(of: settings.curveBends) { tools.refreshPending() }
        .onChange(of: settings.resampling) { tools.refreshPending() }
    }

    private var transformOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Transform").font(.headline)
            Picker("Resampling", selection: $settings.resampling) {
                Text("Smooth").tag(Resampling.smooth)
                Text("Hard Pixels").tag(Resampling.nearest)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            HStack(spacing: 4) {
                icon("Flip Horizontal", "arrow.left.and.right") { tools.flipTransform(horizontally: true) }
                icon("Flip Vertical", "arrow.up.and.down") { tools.flipTransform(horizontally: false) }
                icon("Turn 90° Clockwise", "rotate.right") { tools.turnTransform() }
            }
            Button("Apply") { _ = tools.confirmPending() }
                .buttonStyle(.borderedProminent)
                .help("Keep the result (Return)")
            Button("Cancel") { tools.cancelPending() }
                .help("Put everything back (Escape)")
            Text("Drag inside to move, outside to turn. Hold Shift to keep proportions, or turn in steps.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func icon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).help(title)
    }

    private func toolButton(_ tool: Tool) -> some View {
        let isChosen = settings.tool == tool
        return Button {
            settings.tool = tool
        } label: {
            Image(systemName: tool.symbolName)
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("\(tool.name) (\(tool.key.uppercased()))")
        .accessibilityLabel(tool.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 6) {
            ColorPicker("Color", selection: color(\.foreground))
                .accessibilityLabel("Drawing color")
            ColorPicker("Back", selection: color(\.background))
                .accessibilityLabel("Background color")
            Button("Swap", systemImage: "arrow.up.arrow.down") { settings.swapColors() }
                .accessibilityLabel("Swap colors")
                .help("Swap the two colors (X). Hold Option while drawing to use the background color.")
        }
    }

    private func color(_ path: ReferenceWritableKeyPath<ToolSettings, Pixel>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: settings[keyPath: path].color) },
            set: { settings[keyPath: path] = Pixel(NSColor($0)) })
    }

    @ViewBuilder private var options: some View {
        if settings.tool.usesWidth {
            VStack(alignment: .leading, spacing: 2) {
                Text("Width: \(settings.width)")
                Slider(
                    value: Binding(get: { Double(settings.width) }, set: { settings.width = Int($0.rounded()) }),
                    in: Double(ToolSettings.widths.lowerBound)...Double(ToolSettings.widths.upperBound))
                .accessibilityLabel("Width")
                .accessibilityValue("\(settings.width)")
                .help("Line width ([ and ], or Option with the up and down arrows)")
            }
        }
        if settings.tool.usesFillStyle {
            Picker("Style", selection: $settings.fillStyle) {
                ForEach(FillStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
        }
        switch settings.tool {
        case .curve:
            Picker("Bends", selection: $settings.curveBends) {
                Text("One Bend").tag(1)
                Text("Two Bends").tag(2)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .help("Drag to draw a line, then drag once for each bend. Drag any point to adjust it, and press Return to finish.")
        case .fill:
            VStack(alignment: .leading, spacing: 2) {
                Text("Tolerance: \(settings.tolerance)")
                Slider(
                    value: Binding(
                        get: { Double(settings.tolerance) }, set: { settings.tolerance = Int($0.rounded()) }),
                    in: 0...255)
                .accessibilityLabel("Tolerance")
                .accessibilityValue("\(settings.tolerance)")
                .help("How different a color can be and still be filled")
            }
        case .eyedropper:
            Picker("Pick from", selection: $settings.colorSource) {
                Text("All Layers").tag(ColorSource.allLayers)
                Text("This Layer").tag(ColorSource.activeLayer)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
        case .selection:
            Toggle("Leave out background color", isOn: $settings.selectionOmitsBackground)
                .fixedSize(horizontal: false, vertical: true)
                .help("Pixels in the background color become transparent when you move or paste a selection")
        default:
            EmptyView()
        }
    }
}

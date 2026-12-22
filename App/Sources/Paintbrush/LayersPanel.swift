// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import PaintCore
import SwiftUI

/// The layers at the side of a window, with the top layer first.
struct LayersPanel: View {
    static let width: CGFloat = 210

    @Bindable var model: LayersModel
    let addFromFile: () -> Void
    let addFromClipboard: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            options.padding(10)
            Divider()
            List(selection: Binding(
                get: { model.activeID }, set: { if $0 != model.activeID { model.activate($0) } })) {
                ForEach(model.rows) { row in
                    LayerRow(model: model, row: row)
                }
                .onMove { model.moveRows(from: $0, to: $1) }
            }
            .listStyle(.inset)
            .accessibilityLabel("Layers")
            Divider()
            buttons.padding(8)
        }
        .frame(width: Self.width)
        .controlSize(.small)
    }

    private var options: some View {
        let row = model.activeRow
        return VStack(alignment: .leading, spacing: 6) {
            Picker("Blend", selection: Binding(
                get: { row?.blendMode ?? .normal }, set: { model.setBlendMode($0) })) {
                ForEach(BlendMode.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .accessibilityLabel("Blend mode")
            HStack {
                Text("Opacity")
                Slider(value: Binding(get: { row?.opacity ?? 1 }, set: { model.setOpacity($0) }), in: 0...1) {
                    $0 ? model.beginOpacityChange() : model.endOpacityChange()
                }
                .accessibilityLabel("Opacity")
                Text((row?.opacity ?? 1).formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .disabled(row?.isLocked != false)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            button("New Layer", "plus") { model.add() }
            button("Add Layer from File", "photo.badge.plus", action: addFromFile)
            button("Add Layer from Clipboard", "clipboard", action: addFromClipboard)
            button("Duplicate Layer", "plus.square.on.square") { model.duplicate() }
            button("Merge Down", "arrow.down.to.line") { model.mergeDown() }
                .disabled(!model.canMergeDown)
            Spacer()
            button("Delete Layer", "trash") { model.delete() }
                .disabled(!model.canDelete)
        }
        .buttonStyle(.borderless)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .help(title)
    }
}

private struct LayerRow: View {
    @Bindable var model: LayersModel
    let row: LayersModel.Row

    var body: some View {
        HStack(spacing: 8) {
            Button(row.isVisible ? "Hide \(row.name)" : "Show \(row.name)",
                systemImage: row.isVisible ? "eye" : "eye.slash") { model.toggleVisibility(of: row.id) }
                .help(row.isVisible ? "Hide this layer" : "Show this layer")
                .frame(width: 18)
            thumbnail
            if model.renamingID == row.id {
                RenameField(name: row.name) { name in
                    model.renamingID = nil
                    if let name { model.rename(row.id, to: name) }
                }
            } else {
                Text(row.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(row.isVisible ? .primary : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { model.renamingID = row.id })
                    .help("Double-click to rename")
            }
            Button(row.isLocked ? "Unlock \(row.name)" : "Lock \(row.name)",
                systemImage: row.isLocked ? "lock.fill" : "lock.open") { model.toggleLock(of: row.id) }
                .help(row.isLocked ? "Unlock this layer" : "Lock this layer")
                .opacity(row.isLocked ? 1 : 0.4)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .tag(row.id)
    }

    private var thumbnail: some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                for y in 0..<Int(size.height / 4 + 1) {
                    for x in 0..<Int(size.width / 4 + 1) where (x + y) % 2 == 1 {
                        context.fill(
                            Path(CGRect(x: x * 4, y: y * 4, width: 4, height: 4)), with: .color(Color(white: 0.85)))
                    }
                }
            }
            if let image = model.thumbnails[row.id] {
                Image(decorative: image, scale: 2).resizable().interpolation(.high)
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .border(.separator)
        .frame(width: 36, height: 36)
        .accessibilityHidden(true)
    }

    private var aspectRatio: CGFloat {
        let size = model.document.contents.size
        return min(max(CGFloat(size.width) / CGFloat(size.height), 0.1), 10)
    }
}

/// A name being edited. AppKit's field makes it easy to take the keyboard, and to tell
/// Return from Escape.
private struct RenameField: NSViewRepresentable {
    let name: String
    /// The new name, or nil if it was cancelled.
    let done: (String?) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = Field(string: name)
        field.controlSize = .small
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Layer name")
        return field
    }

    private final class Field: NSTextField {
        /// Takes the keyboard as soon as it appears.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // The list is still being laid out, so wait until it is done.
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated { _ = self?.window?.makeFirstResponder(self) }
            }
        }
    }

    func updateNSView(_ field: NSTextField, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private var done: ((String?) -> Void)?

        init(_ done: @escaping (String?) -> Void) { self.done = done }

        func controlTextDidEndEditing(_ notification: Notification) {
            finish((notification.object as? NSTextField)?.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation) else { return false }
            finish(nil)
            return true
        }

        private func finish(_ name: String?) {
            let done = done
            self.done = nil
            done?(name)
        }
    }
}

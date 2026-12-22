// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import PaintCore

/// The layers of one document, as the layers panel shows them, and the layer commands.
@Observable
final class LayersModel {
    /// What a row shows.
    struct Row: Identifiable, Equatable {
        let id: Layer.ID
        var name: String
        var isVisible: Bool
        var isLocked: Bool
        var opacity: Double
        var blendMode: BlendMode
    }

    /// From top to bottom.
    private(set) var rows: [Row] = []
    private(set) var activeID: Layer.ID
    private(set) var thumbnails: [Layer.ID: CGImage] = [:]
    private(set) var canMergeDown = false
    private(set) var canMergeVisible = false
    private(set) var canFlatten = false
    /// The layer whose name is being edited.
    var renamingID: Layer.ID?
    /// Thumbnails are only made while they can be seen.
    var isShown = false {
        didSet { if isShown && !oldValue { updateThumbnails() } }
    }

    @ObservationIgnored let document: ImageDocument
    @ObservationIgnored private let tools: ToolController
    /// The layers that the thumbnails show.
    @ObservationIgnored private var pictured: [Layer.ID: Layer] = [:]
    @ObservationIgnored private var picturedSize: PixelSize?
    @ObservationIgnored private var isUpdateScheduled = false
    /// Called after choosing a layer, so that the canvas can take the keyboard back.
    @ObservationIgnored var onActivate: (() -> Void)?
    @ObservationIgnored var onLayerCountChange: ((Int) -> Void)?

    init(document: ImageDocument, tools: ToolController) {
        self.document = document
        self.tools = tools
        activeID = document.contents.activeLayerID
        document.onLayersChange = { [weak self] in self?.refresh() }
        refresh()
    }

    var activeRow: Row? { rows.first { $0.id == activeID } }

    func refresh() {
        let contents = document.contents
        let new = contents.layers.reversed().map {
            Row(id: $0.id, name: $0.name, isVisible: $0.isVisible, isLocked: $0.isLocked,
                opacity: $0.opacity, blendMode: $0.blendMode)
        }
        let countChanged = new.count != rows.count
        if new != rows { rows = new }
        if activeID != contents.activeLayerID { activeID = contents.activeLayerID }
        canMergeDown = contents.canMergeDown(activeID)
        canMergeVisible = contents.canMergeVisible
        canFlatten = contents.canFlatten
        if countChanged { onLayerCountChange?(new.count) }

        // Thumbnails can wait until the current event has been dealt with.
        guard isShown, !isUpdateScheduled else { return }
        isUpdateScheduled = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                self?.isUpdateScheduled = false
                self?.updateThumbnails()
            }
        }
    }

    func updateThumbnails() {
        let contents = document.contents
        let ids = Set(contents.layers.map(\.id))
        if picturedSize != contents.size { pictured = [:] }
        picturedSize = contents.size
        for id in thumbnails.keys where !ids.contains(id) {
            pictured[id] = nil
            thumbnails[id] = nil
        }
        for layer in contents.layers {
            if let old = pictured[layer.id], old.content == layer.content, old.transform == layer.transform {
                continue
            }
            pictured[layer.id] = layer
            thumbnails[layer.id] = layer.thumbnail(canvas: contents.size, side: 72)
        }
    }

    // MARK: Commands

    func activate(_ id: Layer.ID) {
        tools.activate(id)
        onActivate?()
    }

    func add() {
        document.perform("New Layer") {
            $0.add(Layer(name: $0.nextLayerName, content: .raster(Bitmap(size: $0.size))))
        }
        tools.deselect()
    }

    /// Adds pixels as a layer of their own, centred on a canvas position. An image that is
    /// larger than the canvas is made to fit instead, and can be resized right away.
    func add(_ pixels: Bitmap, named name: String? = nil, centeredAt point: CGPoint, as command: String) {
        let canvas = document.contents.size
        if pixels.width > canvas.width || pixels.height > canvas.height {
            tools.place(pixels, named: name ?? document.contents.nextLayerName, as: command)
            // So that Return and Escape work.
            onActivate?()
            return
        }
        document.perform(command) {
            let transform = LayerTransform(
                x: (point.x - Double(pixels.width) / 2).rounded(),
                y: (point.y - Double(pixels.height) / 2).rounded())
            let layer = Layer(name: name ?? $0.nextLayerName, content: .raster(pixels), transform: transform)
            $0.add(layer.covering($0.size))
        }
        tools.deselect()
    }

    /// Adds an image file as a layer. A file that has layers is flattened.
    func addFile(at url: URL, centeredAt point: CGPoint) throws {
        let pixels: Bitmap
        if url.pathExtension.lowercased() == "wpaint" {
            let wrapper = try FileWrapper(url: url)
            pixels = Compositor.flatten(try ProjectFile().read(wrapper))
        } else {
            let data = try Data(contentsOf: url)
            pixels = ExportFormat(fileExtension: url.pathExtension) == .openRaster
                ? Compositor.flatten(try OpenRasterFile.read(data).document) : try ImageFile.decode(data)
        }
        add(pixels, named: url.deletingPathExtension().lastPathComponent, centeredAt: point, as: "Add Layer from File")
    }

    func duplicate() {
        document.perform("Duplicate Layer") {
            $0.add($0.activeLayer.duplicated(name: $0.activeLayer.name + " copy"))
        }
        tools.deselect()
    }

    var canDelete: Bool { rows.count > 1 && activeRow?.isLocked == false }

    func delete() {
        guard canDelete else { return }
        document.perform("Delete Layer") { document in _ = document.remove(document.activeLayerID) }
        tools.deselect()
    }

    func rename(_ id: Layer.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        document.perform("Rename Layer") { $0.update(id) { $0.name = name } }
    }

    func toggleVisibility(of id: Layer.ID) {
        guard let row = rows.first(where: { $0.id == id }) else { return }
        document.perform(row.isVisible ? "Hide Layer" : "Show Layer") { $0.update(id) { $0.isVisible.toggle() } }
    }

    func toggleLock(of id: Layer.ID) {
        guard let row = rows.first(where: { $0.id == id }) else { return }
        document.perform(row.isLocked ? "Unlock Layer" : "Lock Layer") { $0.update(id) { $0.isLocked.toggle() } }
    }

    /// Moves rows as a list reports it: `destination` counts the rows before the gap.
    func moveRows(from source: IndexSet, to destination: Int) {
        guard let from = source.first, rows.indices.contains(from) else { return }
        let id = rows[from].id
        let row = destination > from ? destination - 1 : destination
        let index = rows.count - 1 - row
        document.perform("Move Layer") { document in _ = document.move(id, to: index) }
    }

    func canMove(by offset: Int) -> Bool {
        guard let row = rows.firstIndex(where: { $0.id == activeID }) else { return false }
        return rows.indices.contains(row - offset)
    }

    /// Moves the active layer up or down the stack.
    func move(by offset: Int) {
        guard canMove(by: offset), let index = document.contents.index(of: activeID) else { return }
        let id = activeID
        document.perform("Move Layer") { document in _ = document.move(id, to: index + offset) }
    }

    /// Starts a drag of the opacity slider, which is a single undo step.
    func beginOpacityChange() {
        tools.finishPending()
        document.beginStep("Layer Opacity")
    }

    func endOpacityChange() { document.endStep() }

    func setOpacity(_ opacity: Double) {
        let id = activeID
        guard activeRow?.isLocked == false else { return }
        if document.isInStep && !tools.hasPendingWork {
            document.updateLayer(id) { $0.opacity = opacity }
            refresh()
        } else {
            document.perform("Layer Opacity") { $0.update(id) { $0.opacity = opacity } }
        }
    }

    func setBlendMode(_ mode: BlendMode) {
        let id = activeID
        guard activeRow?.isLocked == false else { return }
        document.perform("Blend Mode") { $0.update(id) { $0.blendMode = mode } }
    }

    func mergeDown() {
        let id = activeID
        document.perform("Merge Down") { document in _ = document.mergeDown(id) }
        tools.deselect()
    }

    func mergeVisible() {
        document.perform("Merge Visible") { document in _ = document.mergeVisible() }
        tools.deselect()
    }

    func flatten() {
        document.perform("Flatten Image") { document in _ = document.flatten() }
        tools.deselect()
    }
}

extension BlendMode {
    var name: String {
        switch self {
        case .normal: "Normal"
        case .multiply: "Multiply"
        case .screen: "Screen"
        case .overlay: "Overlay"
        case .darken: "Darken"
        case .lighten: "Lighten"
        case .colorDodge: "Color Dodge"
        case .colorBurn: "Color Burn"
        case .hardLight: "Hard Light"
        case .softLight: "Soft Light"
        case .difference: "Difference"
        }
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// The difference between two versions of a document, holding only what changed.
struct DocumentEdit: Sendable {
    private enum ContentEdit: Sendable {
        case keep
        case patch(BitmapPatch)
        case replace(LayerContent)
    }

    private struct LayerEdit: Sendable {
        /// The layer's new properties, without its content.
        var properties: Layer
        var content: ContentEdit
    }

    private let size: PixelSize
    private let order: [Layer.ID]
    private let activeLayerID: Layer.ID
    private var layerEdits: [Layer.ID: LayerEdit] = [:]
    /// The canvas area to redraw after applying this edit.
    private(set) var area = PixelRect.empty

    /// Finds the edit that turns `old` into `new`. Returns nil if they are the same,
    /// or differ only in which layer is active.
    init?(from old: PaintDocument, to new: PaintDocument) {
        size = new.size
        order = new.layers.map(\.id)
        activeLayerID = new.activeLayerID
        let oldLayers = Dictionary(uniqueKeysWithValues: old.layers.map { ($0.id, $0) })
        let newIDs = Set(order)

        for layer in new.layers {
            guard let before = oldLayers[layer.id] else {
                layerEdits[layer.id] = LayerEdit(
                    properties: layer.withoutContent, content: .replace(layer.content))
                area = area.union(layer.visibleBounds)
                continue
            }
            let (content, changedPixels) = Self.contentEdit(from: before, to: layer)
            let propertiesChanged = before.withoutContent != layer.withoutContent
            if case .keep = content, !propertiesChanged { continue }
            layerEdits[layer.id] = LayerEdit(properties: layer.withoutContent, content: content)

            if let changedPixels, !before.looksDifferent(from: layer) {
                if layer.isVisible {
                    area = area.union(
                        layer.transform.canvasBounds(of: layer.bitmap.size, portion: changedPixels))
                }
            } else if changedPixels != nil || before.looksDifferent(from: layer) {
                area = area.union(before.visibleBounds).union(layer.visibleBounds)
            }
        }
        for layer in old.layers where !newIDs.contains(layer.id) {
            area = area.union(layer.visibleBounds)
        }

        // Layers in both versions that changed places relative to each other.
        let keptBefore = old.layers.filter { newIDs.contains($0.id) }
        let keptAfter = new.layers.filter { oldLayers[$0.id] != nil }
        for (before, after) in zip(keptBefore, keptAfter) where before.id != after.id {
            area = area.union(before.visibleBounds).union(after.visibleBounds)
        }

        area = old.size == new.size ? area.intersection(new.bounds) : new.bounds
        if old.size == new.size && layerEdits.isEmpty && old.layers.map(\.id) == order { return nil }
    }

    /// Applies the edit to the version it was made from.
    func apply(to document: PaintDocument) -> PaintDocument {
        let existing = Dictionary(uniqueKeysWithValues: document.layers.map { ($0.id, $0) })
        let layers = order.map { id -> Layer in
            guard let edit = layerEdits[id] else { return existing[id]! }
            var layer = edit.properties
            switch edit.content {
            case .replace(let content):
                layer.content = content
            case .keep:
                layer.content = existing[id]!.content
            case .patch(let patch):
                layer.content = existing[id]!.content
                layer.modifyBitmap { patch.apply(to: &$0) }
            }
            return layer
        }
        var result = PaintDocument(size: size, layers: layers)!
        result.activate(activeLayerID)
        return result
    }

    /// Roughly how much memory the edit's pixels take.
    var byteCount: Int {
        layerEdits.values.reduce(0) { total, edit in
            switch edit.content {
            case .keep: total
            case .patch(let patch): total + patch.byteCount
            case .replace(.raster(let bitmap)): total + bitmap.byteCount
            }
        }
    }

    /// Also returns the changed part of the layer, in the layer's own pixels.
    private static func contentEdit(from old: Layer, to new: Layer) -> (ContentEdit, PixelRect?) {
        switch (old.content, new.content) {
        case (.raster(let before), .raster(let after)):
            guard before.size == after.size else { return (.replace(new.content), after.bounds) }
            guard let patch = BitmapPatch(from: before, to: after) else { return (.keep, nil) }
            return (.patch(patch), patch.bounds)
        }
    }
}

extension Layer {
    fileprivate var visibleBounds: PixelRect { isVisible ? canvasBounds : .empty }

    /// The layer's properties, holding a tiny stand-in for its pixels.
    fileprivate var withoutContent: Layer {
        var copy = self
        copy.content = Self.placeholder
        return copy
    }

    /// Whether anything other than the pixels themselves changes how the layer is drawn.
    fileprivate func looksDifferent(from other: Layer) -> Bool {
        isVisible != other.isVisible || opacity != other.opacity || blendMode != other.blendMode
            || transform != other.transform || bitmap.size != other.bitmap.size
    }
}

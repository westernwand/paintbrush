// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// An image: a canvas size and a stack of layers.
///
/// There is always at least one layer, layer IDs are unique, and the active layer
/// is always one of the layers. The document is a value, so a copy is a snapshot.
public struct PaintDocument: Equatable, Sendable {
    public let size: PixelSize
    /// The layers from bottom to top.
    public private(set) var layers: [Layer]
    /// The layer that tools draw into.
    public private(set) var activeLayerID: Layer.ID

    /// Creates a document with one layer. Use a clear background for transparency.
    public init(size: PixelSize, background: Pixel = .white) {
        let layer = Layer(name: "Background", content: .raster(Bitmap(size: size, fill: background)))
        self.size = size
        layers = [layer]
        activeLayerID = layer.id
    }

    /// Creates a document from existing layers, with the top one active.
    /// Returns nil if the size isn't positive, there are no layers, or IDs repeat.
    public init?(size: PixelSize, layers: [Layer]) {
        guard size.width > 0, size.height > 0, let top = layers.last,
            Set(layers.map(\.id)).count == layers.count
        else { return nil }
        self.size = size
        self.layers = layers
        activeLayerID = top.id
    }

    public var bounds: PixelRect { PixelRect(size) }

    public var activeLayer: Layer {
        layers.first { $0.id == activeLayerID }!
    }

    public func index(of id: Layer.ID) -> Int? {
        layers.firstIndex { $0.id == id }
    }

    /// Makes a layer active. Returns false if it isn't in the document.
    @discardableResult
    public mutating func activate(_ id: Layer.ID) -> Bool {
        guard index(of: id) != nil else { return false }
        activeLayerID = id
        return true
    }

    /// Inserts a layer directly above the active one and makes it active.
    public mutating func add(_ layer: Layer) {
        precondition(index(of: layer.id) == nil, "The layer is already in the document")
        layers.insert(layer, at: index(of: activeLayerID)! + 1)
        activeLayerID = layer.id
    }

    /// Removes a layer and returns it. The last remaining layer can't be removed.
    /// If it was active, the layer below it becomes active, or else the new bottom one.
    @discardableResult
    public mutating func remove(_ id: Layer.ID) -> Layer? {
        guard layers.count > 1, let i = index(of: id) else { return nil }
        let removed = layers.remove(at: i)
        if activeLayerID == id { activeLayerID = layers[max(0, i - 1)].id }
        return removed
    }

    /// Moves a layer so that it ends up at `newIndex`, limited to the valid range.
    /// Returns false if it isn't in the document.
    @discardableResult
    public mutating func move(_ id: Layer.ID, to newIndex: Int) -> Bool {
        guard let i = index(of: id) else { return false }
        let layer = layers.remove(at: i)
        layers.insert(layer, at: min(max(newIndex, 0), layers.count))
        return true
    }

    /// Draws on the active layer, and returns the canvas area to redraw.
    /// Returns nil, without calling `body`, if the layer is locked or hidden.
    ///
    /// `body` works in the layer's own pixels and returns the area it changed.
    @discardableResult
    public mutating func draw(_ body: (inout Bitmap) -> PixelRect) -> PixelRect? {
        let i = index(of: activeLayerID)!
        guard layers[i].isVisible, !layers[i].isLocked else { return nil }
        var changed = PixelRect.empty
        layers[i].modifyBitmap { changed = body(&$0) }
        return layers[i].transform
            .canvasBounds(of: layers[i].bitmap.size, portion: changed)
            .intersection(bounds)
    }

    /// Changes a layer in place, and returns the canvas area to redraw.
    /// Returns nil if the layer isn't in the document.
    @discardableResult
    public mutating func update(_ id: Layer.ID, _ change: (inout Layer) -> Void) -> PixelRect? {
        guard let i = index(of: id) else { return nil }
        let before = layers[i].canvasBounds
        change(&layers[i])
        precondition(layers[i].id == id, "A layer's identity can't change")
        return before.union(layers[i].canvasBounds).intersection(bounds)
    }
}

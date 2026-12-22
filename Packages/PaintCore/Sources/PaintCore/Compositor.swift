// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Combines a document's visible layers into one image over a transparent base,
/// using Core Graphics.
public enum Compositor {
    /// The whole document as one flattened image.
    public static func flatten(_ document: PaintDocument) -> Bitmap {
        var result = Bitmap(size: document.size)
        result.draw { draw(document, in: $0, area: document.bounds) }
        return result
    }

    /// Redraws part of an image made by `flatten`, leaving the rest untouched.
    /// `image` must be the same size as the document.
    public static func redraw(_ document: PaintDocument, in image: inout Bitmap, area: PixelRect) {
        precondition(image.size == document.size, "The image doesn't match the document")
        let area = area.intersection(document.bounds)
        guard !area.isEmpty else { return }
        image.fill(area, with: .clear)
        image.draw { draw(document, in: $0, area: area) }
    }

    fileprivate static func draw(_ document: PaintDocument, in context: CGContext, area: PixelRect) {
        context.clip(to: CGRect(area))
        for layer in document.layers where layer.isVisible && layer.opacity > 0 {
            guard !layer.canvasBounds.intersection(area).isEmpty else { continue }
            context.saveGState()
            context.setAlpha(layer.opacity)
            context.setBlendMode(layer.blendMode.cgBlendMode)
            layer.transform.draw(layer.bitmap.makeImage(), in: context)
            context.restoreGState()
        }
    }
}

/// Which layers the eyedropper looks at.
public enum ColorSource: CaseIterable, Sendable {
    /// The active layer by itself, ignoring its opacity and blend mode.
    case activeLayer
    /// The image as it looks on the canvas.
    case allLayers
}

extension PaintDocument {
    /// The colour at a canvas position, or nil if it is outside the canvas.
    public func color(at point: PixelPoint, from source: ColorSource) -> Pixel? {
        guard bounds.contains(point) else { return nil }
        var result = Bitmap(width: 1, height: 1)
        result.draw { context in
            context.translateBy(x: -CGFloat(point.x), y: -CGFloat(point.y))
            switch source {
            case .activeLayer:
                activeLayer.transform.draw(activeLayer.bitmap.makeImage(), in: context)
            case .allLayers:
                Compositor.draw(
                    self, in: context, area: PixelRect(x: point.x, y: point.y, width: 1, height: 1))
            }
        }
        return result[0, 0]
    }
}

extension CGRect {
    init(_ rect: PixelRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

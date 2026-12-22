// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// A shape that a tool can draw between two pixels. Both pixels are part of it.
public enum Shape: Hashable, Sendable {
    case line(from: PixelPoint, to: PixelPoint)
    case curve(from: PixelPoint, to: PixelPoint, control1: PixelPoint, control2: PixelPoint)
    case rectangle(from: PixelPoint, to: PixelPoint)
    case roundedRectangle(from: PixelPoint, to: PixelPoint)
    case ellipse(from: PixelPoint, to: PixelPoint)

    private var isOpen: Bool {
        switch self {
        case .line, .curve: true
        case .rectangle, .roundedRectangle, .ellipse: false
        }
    }

    /// The path through the given position inside each pixel.
    fileprivate func path(offset: CGFloat) -> CGPath {
        func at(_ p: PixelPoint) -> CGPoint {
            CGPoint(x: CGFloat(p.x) + offset, y: CGFloat(p.y) + offset)
        }
        func box(_ a: PixelPoint, _ b: PixelPoint) -> CGRect {
            CGRect(
                x: CGFloat(min(a.x, b.x)) + offset, y: CGFloat(min(a.y, b.y)) + offset,
                width: CGFloat(abs(a.x - b.x)), height: CGFloat(abs(a.y - b.y)))
        }
        return Self.path(self, at: at, box: box)
    }

    /// The path around the outside of the pixels, for filling without an outline.
    fileprivate var outerPath: CGPath {
        Self.path(
            self, at: { CGPoint(x: $0.x, y: $0.y) },
            box: { CGRect(PixelRect(from: $0, to: $1)) })
    }

    private static func path(
        _ shape: Shape, at: (PixelPoint) -> CGPoint, box: (PixelPoint, PixelPoint) -> CGRect
    ) -> CGPath {
        let path = CGMutablePath()
        switch shape {
        case .line(let start, let end):
            path.move(to: at(start))
            path.addLine(to: at(end))
        case .curve(let start, let end, let control1, let control2):
            path.move(to: at(start))
            path.addCurve(to: at(end), control1: at(control1), control2: at(control2))
        case .rectangle(let a, let b):
            path.addRect(box(a, b))
        case .roundedRectangle(let a, let b):
            let rect = box(a, b)
            // The original's proportions: a fifth of each side, up to 15 pixels.
            path.addRoundedRect(
                in: rect, cornerWidth: min(rect.width / 5, 15).rounded(.down),
                cornerHeight: min(rect.height / 5, 15).rounded(.down))
        case .ellipse(let a, let b):
            path.addEllipse(in: box(a, b))
        }
        return path
    }

    /// Draws the shape on a bitmap. Used by `Bitmap.draw(_:stroke:fill:width:)`.
    fileprivate func draw(on bitmap: inout Bitmap, stroke: Paint?, fill: Paint?, width: Int) -> PixelRect {
        let width = max(1, width)
        let stroke = stroke.flatMap { $0.hasEffect ? $0 : nil }
        let fill = fill.flatMap { $0.hasEffect && !isOpen ? $0 : nil }
        guard stroke != nil || fill != nil else { return .empty }

        let outline = path(offset: strokeOffset(width: width))
        let filled = stroke == nil ? outerPath : outline
        let reach = stroke == nil ? 0 : strokeReach(width: width)
        let area = PixelRect(
            covering: filled.boundingBoxOfPath.insetBy(dx: -reach, dy: -reach))
            .intersection(bitmap.bounds)
        guard !area.isEmpty else { return .empty }

        bitmap.draw { context in
            context.setShouldAntialias(false)
            if let fill {
                context.setBlendMode(fill.cgBlendMode)
                context.setFillColor(fill.cgColor)
                context.addPath(filled)
                context.fillPath()
            }
            if let stroke {
                context.setBlendMode(stroke.cgBlendMode)
                context.setStrokeColor(stroke.cgColor)
                context.setLineWidth(CGFloat(width))
                context.setLineCap(.round)
                // Rectangles keep square corners.
                if case .rectangle = self { context.setLineJoin(.miter) } else { context.setLineJoin(.round) }
                context.addPath(outline)
                context.strokePath()
            }
        }
        return area
    }
}

/// Where a line runs inside each pixel so that it covers exactly `width` pixels:
/// through the centre for odd widths, and along the edge for even ones.
func strokeOffset(width: Int) -> CGFloat {
    width % 2 == 1 ? 0.5 : 0
}

/// How far a line can reach from its path. Core Graphics' hard-edged round ends
/// sometimes cover one pixel more than their radius.
func strokeReach(width: Int) -> CGFloat {
    CGFloat(width) / 2 + 1
}

extension Bitmap {
    /// Draws a hard-edged shape, and returns the area it may have changed.
    ///
    /// An outline is centred on the shape's edge pixels, so wide outlines reach
    /// outside it. Lines and curves are never filled.
    @discardableResult
    public mutating func draw(
        _ shape: Shape, stroke: Paint? = nil, fill: Paint? = nil, width: Int = 1
    ) -> PixelRect {
        shape.draw(on: &self, stroke: stroke, fill: fill, width: width)
    }
}

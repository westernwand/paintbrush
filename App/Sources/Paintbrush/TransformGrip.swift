// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import PaintCore

/// What part of the Free Transform box is being dragged, and what that does.
enum TransformGrip: Equatable {
    /// A corner or a side. Each value is -1, 0 or 1: the direction from the box's centre,
    /// before it was turned.
    case handle(Int, Int)
    case move
    case rotate

    /// Finds what a click grabs: a handle, the inside to move it, or the outside to turn it.
    init(at point: CGPoint, on transform: LayerTransform, size: PixelSize, zoom: CGFloat) {
        let box = Box(transform, size)
        let position = box.local(point)
        let reach = GuideView.reach / zoom
        let halfWidth = abs(box.width) / 2, halfHeight = abs(box.height) / 2
        let isInside = abs(position.x) <= halfWidth && abs(position.y) <= halfHeight
        // The handles of a tiny box would leave no room to grab it and move it.
        if !(isInside && min(halfWidth, halfHeight) < reach * 1.5) {
            var nearest: (grip: TransformGrip, distance: CGFloat)?
            for x in -1...1 {
                for y in -1...1 where x != 0 || y != 0 {
                    let handle = CGPoint(x: CGFloat(x) * box.width / 2, y: CGFloat(y) * box.height / 2)
                    let distance = hypot(handle.x - position.x, handle.y - position.y)
                    if distance <= reach && distance < nearest?.distance ?? .infinity {
                        nearest = (.handle(x, y), distance)
                    }
                }
            }
            if let nearest {
                self = nearest.grip
                return
            }
        }
        self = isInside ? .move : .rotate
    }

    /// The transform after dragging from one canvas position to another.
    /// `isSnapping` keeps the proportions, or turns in steps of 15°.
    func dragged(
        _ start: LayerTransform, size: PixelSize, from: CGPoint, to: CGPoint, isSnapping: Bool
    ) -> LayerTransform {
        let box = Box(start, size)
        var result = start
        switch self {
        case .move:
            result.x += (to.x - from.x).rounded()
            result.y += (to.y - from.y).rounded()
        case .rotate:
            let turned = atan2(to.y - box.center.y, to.x - box.center.x)
                - atan2(from.y - box.center.y, from.x - box.center.x)
            result.rotation = start.rotation + turned
            if isSnapping {
                let step = Double.pi / 12
                result.rotation = (result.rotation / step).rounded() * step
            }
        case .handle(let x, let y):
            let a = box.local(from), b = box.local(to)
            var width = box.width + (b.x - a.x) * CGFloat(x)
            var height = box.height + (b.y - a.y) * CGFloat(y)
            if isSnapping {
                let factorX = abs(width / box.width), factorY = abs(height / box.height)
                let factor = x == 0 ? factorY : y == 0 ? factorX : max(factorX, factorY)
                width = (width < 0 ? -1 : 1) * abs(box.width) * factor
                height = (height < 0 ? -1 : 1) * abs(box.height) * factor
            }
            if start.isUpright { (width, height) = (width.rounded(), height.rounded()) }
            // Never quite flat, as that couldn't be undone by dragging back.
            if abs(width) < 1 { width = width < 0 ? -1 : 1 }
            if abs(height) < 1 { height = height < 0 ? -1 : 1 }
            result.scaleX = width / Double(size.width)
            result.scaleY = height / Double(size.height)
            // The opposite side stays where it is.
            let center = box.canvas(CGPoint(
                x: CGFloat(x) * (width - box.width) / 2, y: CGFloat(y) * (height - box.height) / 2))
            result.x = center.x - Double(size.width) / 2
            result.y = center.y - Double(size.height) / 2
        }
        return result
    }

    /// The box as seen from its centre. Sizes are negative when it is flipped.
    private struct Box {
        let center: CGPoint
        let width: CGFloat
        let height: CGFloat
        let sine: CGFloat
        let cosine: CGFloat

        init(_ transform: LayerTransform, _ size: PixelSize) {
            center = CGPoint(x: transform.x + Double(size.width) / 2, y: transform.y + Double(size.height) / 2)
            width = Double(size.width) * transform.scaleX
            height = Double(size.height) * transform.scaleY
            sine = sin(transform.rotation)
            cosine = cos(transform.rotation)
        }

        func local(_ point: CGPoint) -> CGPoint {
            let x = point.x - center.x, y = point.y - center.y
            return CGPoint(x: x * cosine + y * sine, y: y * cosine - x * sine)
        }

        func canvas(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: center.x + point.x * cosine - point.y * sine,
                y: center.y + point.x * sine + point.y * cosine)
        }
    }
}

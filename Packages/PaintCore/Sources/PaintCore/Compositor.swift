// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// Combines a document's visible layers into one image over a transparent base.
public enum Compositor {
    /// The whole document as one flattened image.
    public static func flatten(_ document: PaintDocument) -> Bitmap {
        var result = Bitmap(size: document.size)
        draw(document, into: &result, area: document.bounds)
        return result
    }

    /// Redraws part of an image made by `flatten`, leaving the rest untouched.
    /// `image` must be the same size as the document.
    public static func redraw(_ document: PaintDocument, in image: inout Bitmap, area: PixelRect) {
        precondition(image.size == document.size, "The image doesn't match the document")
        let area = area.intersection(document.bounds)
        image.fill(area, with: .clear)
        draw(document, into: &image, area: area)
    }

    private static func draw(_ document: PaintDocument, into image: inout Bitmap, area: PixelRect) {
        guard !area.isEmpty else { return }
        var row = [Pixel](repeating: .clear, count: area.width)
        let imageWidth = image.width

        for layer in document.layers where layer.isVisible {
            let opacity = UInt32((layer.opacity * 255).rounded())
            let covered = layer.canvasBounds.intersection(area)
            guard opacity > 0, !covered.isEmpty else { continue }

            let source = layer.bitmap
            let sampler = Sampler(transform: layer.transform, size: source.size)
            source.withPixels { source in
                image.withMutablePixels { image in
                    row.withUnsafeMutableBufferPointer { row in
                        let row = UnsafeMutableBufferPointer(rebasing: row[..<covered.width])
                        for y in covered.y..<covered.maxY {
                            sampler.read(source, x: covered.x, y: y, into: row)
                            let start = y * imageWidth + covered.x
                            let target = UnsafeMutableBufferPointer(
                                rebasing: image[start..<(start + covered.width)])
                            if layer.blendMode == .normal {
                                drawNormal(row, onto: target, opacity: opacity)
                            } else {
                                drawBlended(row, onto: target, opacity: opacity, mode: layer.blendMode)
                            }
                        }
                    }
                }
            }
        }
    }

    private static func drawNormal(
        _ source: UnsafeMutableBufferPointer<Pixel>,
        onto target: UnsafeMutableBufferPointer<Pixel>, opacity: UInt32
    ) {
        for i in source.indices {
            let s = source[i].scaled(by: opacity)
            if s.a == 255 {
                target[i] = s
            } else if s.a > 0 {
                let t = target[i], rest = 255 - UInt32(s.a)
                // Premultiplied colours never exceed alpha, so these sums fit in 8 bits.
                target[i] = Pixel(
                    premultipliedRed: s.r + UInt8(multiply255(UInt32(t.r), rest)),
                    green: s.g + UInt8(multiply255(UInt32(t.g), rest)),
                    blue: s.b + UInt8(multiply255(UInt32(t.b), rest)),
                    alpha: s.a + UInt8(multiply255(UInt32(t.a), rest)))
            }
        }
    }

    private static func drawBlended(
        _ source: UnsafeMutableBufferPointer<Pixel>,
        onto target: UnsafeMutableBufferPointer<Pixel>, opacity: UInt32, mode: BlendMode
    ) {
        for i in source.indices {
            let s = source[i].scaled(by: opacity)
            guard s.a > 0 else { continue }
            let t = target[i]
            guard t.a > 0 else {
                target[i] = s
                continue
            }
            let sa = Float(s.a), ta = Float(t.a)

            @inline(__always) func channel(_ sc: UInt8, _ tc: UInt8) -> UInt8 {
                let sc = Float(sc), tc = Float(tc)
                let mixed = mode.blend(backdrop: tc / ta, source: sc / sa)
                let value = (sc * (255 - ta) + tc * (255 - sa) + sa * ta * mixed) / 255
                return UInt8(min(max(value.rounded(), 0), 255))
            }
            target[i] = Pixel(
                premultipliedRed: channel(s.r, t.r),
                green: channel(s.g, t.g),
                blue: channel(s.b, t.b),
                alpha: s.a + UInt8(multiply255(UInt32(t.a), 255 - UInt32(s.a))))
        }
    }
}

extension Pixel {
    /// This pixel faded by an opacity in 0...255.
    @inline(__always)
    fileprivate func scaled(by opacity: UInt32) -> Pixel {
        if opacity == 255 { return self }
        return Pixel(
            premultipliedRed: UInt8(multiply255(UInt32(r), opacity)),
            green: UInt8(multiply255(UInt32(g), opacity)),
            blue: UInt8(multiply255(UInt32(b), opacity)),
            alpha: UInt8(multiply255(UInt32(a), opacity)))
    }
}

/// Reads rows of a layer's pixels as they appear on the canvas.
private struct Sampler {
    private enum Kind {
        case offset(x: Int, y: Int)
        case nearest(InverseMap)
        case smooth(InverseMap)
        case nothing
    }

    private let size: PixelSize
    private let kind: Kind

    init(transform: LayerTransform, size: PixelSize) {
        self.size = size
        if let offset = transform.wholePixelOffset {
            kind = .offset(x: offset.x, y: offset.y)
        } else if let map = transform.canvasToLayer(size: size) {
            kind = transform.resampling == .smooth ? .smooth(map) : .nearest(map)
        } else {
            kind = .nothing
        }
    }

    /// Fills `row` with the canvas pixels starting at (`x`, `y`), which must be
    /// inside the layer's canvas bounds.
    func read(
        _ source: UnsafeBufferPointer<Pixel>, x: Int, y: Int,
        into row: UnsafeMutableBufferPointer<Pixel>
    ) {
        switch kind {
        case .offset(let dx, let dy):
            let start = (y - dy) * size.width + (x - dx)
            _ = row.update(fromContentsOf: source[start..<(start + row.count)])
        case .nearest(let map):
            for i in row.indices {
                let (u, v) = position(map, x + i, y)
                row[i] = pixel(source, u.rounded(.down), v.rounded(.down))
            }
        case .smooth(let map):
            for i in row.indices {
                let (u, v) = position(map, x + i, y)
                row[i] = bilinear(source, u - 0.5, v - 0.5)
            }
        case .nothing:
            row.update(repeating: .clear)
        }
    }

    /// The layer position under the centre of a canvas pixel.
    @inline(__always)
    private func position(_ m: InverseMap, _ x: Int, _ y: Int) -> (Double, Double) {
        let px = Double(x) + 0.5, py = Double(y) + 0.5
        return (m.a * px + m.b * py + m.tx, m.c * px + m.d * py + m.ty)
    }

    @inline(__always)
    private func pixel(_ source: UnsafeBufferPointer<Pixel>, _ u: Double, _ v: Double) -> Pixel {
        guard u >= 0, v >= 0, u < Double(size.width), v < Double(size.height) else { return .clear }
        return source[Int(v) * size.width + Int(u)]
    }

    @inline(__always)
    private func bilinear(_ source: UnsafeBufferPointer<Pixel>, _ u: Double, _ v: Double) -> Pixel {
        let left = u.rounded(.down), top = v.rounded(.down)
        let fx = Float(u - left), fy = Float(v - top)
        let p00 = pixel(source, left, top), p10 = pixel(source, left + 1, top)
        let p01 = pixel(source, left, top + 1), p11 = pixel(source, left + 1, top + 1)

        @inline(__always) func mix(_ a: UInt8, _ b: UInt8, _ c: UInt8, _ d: UInt8) -> UInt8 {
            let upper = Float(a) * (1 - fx) + Float(b) * fx
            let lower = Float(c) * (1 - fx) + Float(d) * fx
            return UInt8(min(max((upper * (1 - fy) + lower * fy).rounded(), 0), 255))
        }
        return Pixel(
            premultipliedRed: mix(p00.r, p10.r, p01.r, p11.r),
            green: mix(p00.g, p10.g, p01.g, p11.g),
            blue: mix(p00.b, p10.b, p01.b, p11.b),
            alpha: mix(p00.a, p10.a, p01.a, p11.a))
    }
}

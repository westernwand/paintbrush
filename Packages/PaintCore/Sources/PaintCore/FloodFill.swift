// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

extension Bitmap {
    /// Fills the area of similar pixels connected to `start`, like a paint bucket.
    /// Returns the smallest rectangle around the filled area.
    ///
    /// Pixels connect along their sides, not their corners. A pixel belongs if no
    /// channel differs from the one at `start` by more than `tolerance`.
    ///
    /// The filled pixels are replaced, not painted over, so a see-through colour
    /// makes them see-through. A fully transparent colour erases them.
    @discardableResult
    public mutating func floodFill(
        from start: PixelPoint, with paint: Paint, tolerance: Int = 0
    ) -> PixelRect {
        guard bounds.contains(start) else { return .empty }
        if paint.effect == .erase && paint.preservesAlpha { return .empty }

        let target = self[start.x, start.y]
        let width = width, height = height
        let tolerance = min(max(tolerance, 0), 255)
        var filled = [Bool](repeating: false, count: width * height)
        var area = PixelRect.empty

        withPixels { pixels in
            filled.withUnsafeMutableBufferPointer { filled in
                @inline(__always) func belongs(_ i: Int) -> Bool {
                    !filled[i] && pixels[i].isSimilar(to: target, tolerance: tolerance)
                }
                var seeds = [start]
                while let seed = seeds.popLast() {
                    let row = seed.y * width
                    guard belongs(row + seed.x) else { continue }
                    var left = seed.x, right = seed.x
                    while left > 0 && belongs(row + left - 1) { left -= 1 }
                    while right < width - 1 && belongs(row + right + 1) { right += 1 }
                    for i in (row + left)...(row + right) { filled[i] = true }
                    area = area.union(PixelRect(x: left, y: seed.y, width: right - left + 1, height: 1))

                    // One seed for each separate run that touches this one.
                    for y in [seed.y - 1, seed.y + 1] where y >= 0 && y < height {
                        var inRun = false
                        for x in left...right {
                            let matches = belongs(y * width + x)
                            if matches && !inRun { seeds.append(PixelPoint(x: x, y: y)) }
                            inRun = matches
                        }
                    }
                }
            }
        }

        withMutablePixels { pixels in
            for y in area.y..<area.maxY {
                for i in (y * width + area.x)..<(y * width + area.maxX) where filled[i] {
                    pixels[i] = paint.replacing(pixels[i])
                }
            }
        }
        return area
    }
}

extension Pixel {
    @inline(__always)
    fileprivate func isSimilar(to other: Pixel, tolerance: Int) -> Bool {
        if self == other { return true }
        if tolerance == 0 { return false }
        return abs(Int(r) - Int(other.r)) <= tolerance && abs(Int(g) - Int(other.g)) <= tolerance
            && abs(Int(b) - Int(other.b)) <= tolerance && abs(Int(a) - Int(other.a)) <= tolerance
    }
}

extension Paint {
    fileprivate func replacing(_ old: Pixel) -> Pixel {
        switch effect {
        case .erase: return .clear
        case .color(let new) where !preservesAlpha: return new
        case .color(let new):
            // The new colour laid over the old one, keeping the old alpha.
            let alpha = UInt32(old.a), rest = 255 - UInt32(new.a)
            func mix(_ n: UInt8, _ o: UInt8) -> UInt8 {
                UInt8(min(255, multiply255(UInt32(n), alpha) + multiply255(UInt32(o), rest)))
            }
            return Pixel(
                premultipliedRed: mix(new.r, old.r), green: mix(new.g, old.g),
                blue: mix(new.b, old.b), alpha: old.a)
        }
    }
}

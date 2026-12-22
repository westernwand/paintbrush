// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

/// The pixels that turn one bitmap into another of the same size.
///
/// Each changed row stores one run, from its first changed pixel to its last, so a
/// long diagonal stroke takes far less memory than the rectangle around it.
struct BitmapPatch: Sendable {
    private struct Run: Sendable {
        var start: Int
        var count: Int
    }

    private var runs: [Run] = []
    private var pixels: [Pixel] = []
    /// The smallest rectangle containing every changed pixel.
    private(set) var bounds = PixelRect.empty

    /// Returns nil if the bitmaps are identical. They must be the same size.
    init?(from old: Bitmap, to new: Bitmap) {
        precondition(old.size == new.size, "Patches need bitmaps of the same size")
        let width = old.width
        old.withPixels { old in
            new.withPixels { new in
                // Untouched copies share storage, so there is nothing to compare.
                if old.baseAddress == new.baseAddress { return }
                for y in 0..<(old.count / width) {
                    let row = y * width
                    var first = row
                    let end = row + width
                    while first < end && old[first] == new[first] { first += 1 }
                    if first == end { continue }
                    var last = end - 1
                    while old[last] == new[last] { last -= 1 }

                    let count = last - first + 1
                    runs.append(Run(start: first, count: count))
                    pixels.append(contentsOf: new[first...last])
                    bounds = bounds.union(PixelRect(x: first - row, y: y, width: count, height: 1))
                }
            }
        }
        if runs.isEmpty { return nil }
    }

    func apply(to bitmap: inout Bitmap) {
        bitmap.withMutablePixels { target in
            var next = 0
            for run in runs {
                for i in 0..<run.count { target[run.start + i] = pixels[next + i] }
                next += run.count
            }
        }
    }

    var byteCount: Int {
        pixels.count * MemoryLayout<Pixel>.stride + runs.count * MemoryLayout<Run>.stride
    }
}

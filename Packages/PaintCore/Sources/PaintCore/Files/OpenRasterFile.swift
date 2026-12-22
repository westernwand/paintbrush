// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// Imports and exports layered OpenRaster files (`.ora`).
/// See https://www.openraster.org for the specification.
public enum OpenRasterFile {
    /// Something in an imported file that the app can't represent.
    public enum Note: CaseIterable, Sendable {
        /// A layer group was merged into one layer, to keep the image looking the same.
        case mergedGroup
        /// A layer used a blend mode the app doesn't have, and now uses Normal.
        case replacedBlendMode
        /// Something other than a pixel layer was left out.
        case skippedContent
    }

    public struct Imported: Sendable {
        public var document: PaintDocument
        public var notes: Set<Note>
    }

    private static let mimeType = "image/openraster"

    // MARK: Export

    /// The format has no scale or rotation, so those are applied to the exported pixels.
    public static func write(_ document: PaintDocument) throws -> Data {
        var stack = ""
        var images: [(name: String, contents: Data)] = []
        // OpenRaster lists layers from top to bottom.
        for (i, layer) in document.layers.enumerated().reversed() {
            let (bitmap, x, y) = layer.withTransformApplied(canvas: document.bounds)
            let source = "data/layer\(i).png"
            images.append((source, try ImageFile.encode(bitmap, as: .png)))
            stack += """
                    <layer name="\(escaped(layer.name))" src="\(source)" x="\(x)" y="\(y)" \
                opacity="\(layer.opacity)" visibility="\(layer.isVisible ? "visible" : "hidden")" \
                composite-op="\(layer.blendMode.openRasterName)"/>

                """
        }
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <image version="0.0.6" w="\(document.size.width)" h="\(document.size.height)">
              <stack>
            \(stack)  </stack>
            </image>

            """
        let merged = Compositor.flatten(document)
        return try ZipArchive.make(
            // The type has to come first.
            [("mimetype", Data(mimeType.utf8)), ("stack.xml", Data(xml.utf8))] + images + [
                ("mergedimage.png", try ImageFile.encode(merged, as: .png)),
                ("Thumbnails/thumbnail.png", try ImageFile.encode(merged.thumbnail(maxSide: 256), as: .png)),
            ])
    }

    private static func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result += "&#\(scalar.value);"
            // XML can't contain other control characters, or these two.
            case _ where scalar.value < 0x20 || scalar.value == 0xfffe || scalar.value == 0xffff: break
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    // MARK: Import

    public static func read(_ data: Data) throws -> Imported {
        let archive = try ZipArchive(data)
        guard let type = try archive.contents(of: "mimetype"),
            String(decoding: type, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == mimeType
        else { throw FileError.wrongFormat }
        guard let xml = try archive.contents(of: "stack.xml") else { throw FileError.damaged("stack.xml") }

        let parser = StackParser()
        let (size, root) = try parser.parse(xml)
        guard size.isSupported else { throw FileError.tooLarge }

        var reader = Reader(archive: archive, size: size, notes: parser.notes)
        var layers = try reader.layers(in: root)
        if layers.isEmpty { layers = [Layer(name: "Background", content: .raster(Bitmap(size: size)))] }
        guard let document = PaintDocument(size: size, layers: layers) else {
            throw FileError.damaged("stack.xml")
        }
        return Imported(document: document, notes: reader.notes)
    }

    private struct Reader {
        let archive: ZipArchive
        let size: PixelSize
        var notes: Set<Note>
        /// Limits how much memory the layers of one file can take together.
        private var pixelsLeft = 1 << 31

        init(archive: ZipArchive, size: PixelSize, notes: Set<Note>) {
            self.archive = archive
            self.size = size
            self.notes = notes
        }

        /// The layers in a group, from bottom to top.
        mutating func layers(in group: StackNode) throws -> [Layer] {
            var result: [Layer] = []
            for node in group.children.reversed() {
                switch node.kind {
                case .layer(let source, let x, let y):
                    guard let data = try archive.contents(of: source) else {
                        throw FileError.damaged("the layer “\(node.name)”")
                    }
                    let bitmap: Bitmap
                    do {
                        bitmap = try ImageFile.decode(data)
                    } catch FileError.wrongFormat {
                        notes.insert(.skippedContent)  // An SVG layer, for example.
                        continue
                    }
                    pixelsLeft -= bitmap.width * bitmap.height
                    guard pixelsLeft >= 0 else { throw FileError.tooLarge }
                    result.append(Layer(
                        name: node.name, content: .raster(bitmap),
                        transform: LayerTransform(x: Double(x), y: Double(y)),
                        opacity: node.opacity, blendMode: blendMode(node), isVisible: node.isVisible))
                case .group(let isIsolated):
                    result += try ungroup(node, isIsolated: isIsolated)
                }
            }
            return result
        }

        /// The app has no groups. This takes one apart if the image will look the same,
        /// and merges it into a single layer if not.
        private mutating func ungroup(_ group: StackNode, isIsolated: Bool) throws -> [Layer] {
            var layers = try layers(in: group)
            let mode = isIsolated ? blendMode(group) : .normal
            let isPlain = mode == .normal && group.opacity == 1
                && layers.allSatisfy { $0.blendMode == .normal || !$0.isVisible }

            if !isIsolated || isPlain || layers.count <= 1 {
                for i in layers.indices {
                    layers[i].opacity *= group.opacity
                    layers[i].isVisible = layers[i].isVisible && group.isVisible
                    // The bottom layer of an isolated group has nothing to blend with.
                    if isIsolated && layers.count == 1 { layers[i].blendMode = mode }
                }
                return layers
            }
            notes.insert(.mergedGroup)
            pixelsLeft -= size.width * size.height
            guard pixelsLeft >= 0 else { throw FileError.tooLarge }
            let merged = Compositor.flatten(PaintDocument(size: size, layers: layers)!)
            return [Layer(
                name: group.name, content: .raster(merged), opacity: group.opacity,
                blendMode: mode, isVisible: group.isVisible)]
        }

        private mutating func blendMode(_ node: StackNode) -> BlendMode {
            if let mode = BlendMode(openRasterName: node.compositeOp) { return mode }
            notes.insert(.replacedBlendMode)
            return .normal
        }
    }
}

extension BlendMode {
    fileprivate var openRasterName: String {
        switch self {
        case .normal: "svg:src-over"
        case .multiply: "svg:multiply"
        case .screen: "svg:screen"
        case .overlay: "svg:overlay"
        case .darken: "svg:darken"
        case .lighten: "svg:lighten"
        case .colorDodge: "svg:color-dodge"
        case .colorBurn: "svg:color-burn"
        case .hardLight: "svg:hard-light"
        case .softLight: "svg:soft-light"
        case .difference: "svg:difference"
        }
    }

    fileprivate init?(openRasterName name: String) {
        guard let mode = Self.allCases.first(where: { $0.openRasterName == name }) else { return nil }
        self = mode
    }
}

extension Layer {
    /// The layer's pixels as they appear on the canvas, and where they go.
    fileprivate func withTransformApplied(canvas: PixelRect) -> (Bitmap, x: Int, y: Int) {
        if let offset = transform.wholePixelOffset { return (bitmap, offset.x, offset.y) }
        // Keep the parts outside the canvas, unless the layer is enormous.
        var area = canvasBounds
        if !PixelSize(width: area.width, height: area.height).isSupported { area = area.intersection(canvas) }
        if area.isEmpty { return (Bitmap(width: 1, height: 1), 0, 0) }
        var result = Bitmap(width: area.width, height: area.height)
        result.draw { context in
            context.translateBy(x: -CGFloat(area.x), y: -CGFloat(area.y))
            transform.draw(bitmap.makeImage(), in: context)
        }
        return (result, area.x, area.y)
    }
}

extension Bitmap {
    /// A copy that fits in a square, keeping its proportions. Never larger than the original.
    func thumbnail(maxSide: Int) -> Bitmap {
        let scale = min(1, Double(maxSide) / Double(max(width, height)))
        var result = Bitmap(
            width: max(1, Int((Double(width) * scale).rounded())),
            height: max(1, Int((Double(height) * scale).rounded())))
        let target = result.size
        result.draw { context in
            context.interpolationQuality = .high
            context.translateBy(x: 0, y: CGFloat(target.height))
            context.scaleBy(x: 1, y: -1)
            context.draw(makeImage(), in: CGRect(x: 0, y: 0, width: target.width, height: target.height))
        }
        return result
    }
}

// MARK: stack.xml

/// A layer or a group in `stack.xml`. Children are listed from top to bottom.
private struct StackNode {
    enum Kind {
        case layer(source: String, x: Int, y: Int)
        case group(isIsolated: Bool)
    }

    var kind: Kind
    var name: String
    var opacity: Double
    var isVisible: Bool
    var compositeOp: String
    var children: [StackNode] = []
}

private final class StackParser: NSObject, XMLParserDelegate {
    private(set) var notes: Set<OpenRasterFile.Note> = []
    private var size: PixelSize?
    /// The groups that are open at this point in the file.
    private var open: [StackNode] = []
    private var root: StackNode?
    private var isDamaged = false

    func parse(_ xml: Data) throws -> (PixelSize, StackNode) {
        let parser = XMLParser(data: xml)
        parser.delegate = self
        guard parser.parse(), !isDamaged, let size, let root else { throw FileError.damaged("stack.xml") }
        return (size, root)
    }

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        func whole(_ key: String) -> Int {
            // Some apps write positions with a decimal point.
            guard let value = Double(attributes[key] ?? "0"), abs(value) < 1e9 else { return 0 }
            return Int(value.rounded())
        }
        func node(_ kind: StackNode.Kind) -> StackNode {
            let opacity = Double(attributes["opacity"] ?? "1") ?? 1
            return StackNode(
                kind: kind, name: attributes["name"] ?? "", opacity: min(max(opacity, 0), 1),
                isVisible: attributes["visibility"] != "hidden",
                compositeOp: attributes["composite-op"] ?? "svg:src-over")
        }
        switch element {
        case "image":
            size = PixelSize(width: whole("w"), height: whole("h"))
        case "stack":
            // Real files nest a few levels. This stops one made to exhaust the stack.
            guard open.count < 100, root == nil else { return fail(parser) }
            open.append(node(.group(isIsolated: attributes["isolation"] != "auto")))
        case "layer":
            guard let source = attributes["src"], !open.isEmpty else { return fail(parser) }
            open[open.count - 1].children.append(node(.layer(source: source, x: whole("x"), y: whole("y"))))
        default:
            notes.insert(.skippedContent)
        }
    }

    func parser(
        _ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?
    ) {
        guard element == "stack", let finished = open.popLast() else { return }
        if open.isEmpty { root = finished } else { open[open.count - 1].children.append(finished) }
    }

    private func fail(_ parser: XMLParser) {
        isDamaged = true
        parser.abortParsing()
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Reads and writes the app's own format, `.wpaint`.
///
/// A project is a package: a folder that macOS shows as one file.
///
///     document.json          the canvas and each layer's properties
///     layers/<layer ID>.png  each layer's own pixels, before its transform
///     preview.png            the flattened image
///
/// Keep one `ProjectFile` for each open document. It remembers what it last read or
/// wrote, so that saving again only encodes the layers that changed.
public final class ProjectFile {
    /// Raise this when older versions of the app would misread new files.
    static let formatVersion = 1

    private static let documentName = "document.json"
    private static let layersName = "layers"
    private static let previewName = "preview.png"

    private var saved: [Layer.ID: (bitmap: Bitmap, file: FileWrapper)] = [:]

    public init() {}

    // MARK: Writing

    /// The document as a package, ready to be written to disk.
    public func write(_ document: PaintDocument) throws -> FileWrapper {
        var written: [Layer.ID: (bitmap: Bitmap, file: FileWrapper)] = [:]
        let layersFolder = FileWrapper(directoryWithFileWrappers: [:])
        // With this name, macOS can match unchanged layers with the previous save and
        // link to them instead of writing them again.
        layersFolder.filename = Self.layersName
        for layer in document.layers {
            let bitmap = layer.bitmap
            let file: FileWrapper
            if let previous = saved[layer.id], previous.bitmap == bitmap {
                file = previous.file
            } else {
                file = FileWrapper(regularFileWithContents: try ImageFile.encode(bitmap, as: .png))
                file.preferredFilename = Self.fileName(layer.id)
            }
            layersFolder.addFileWrapper(file)
            written[layer.id] = (bitmap, file)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let package = FileWrapper(directoryWithFileWrappers: [
            Self.documentName: FileWrapper(
                regularFileWithContents: try encoder.encode(ProjectDescription(document))),
            Self.layersName: layersFolder,
            Self.previewName: FileWrapper(
                regularFileWithContents: try ImageFile.encode(Compositor.flatten(document), as: .png)),
        ])
        saved = written
        return package
    }

    // MARK: Reading

    public func read(_ package: FileWrapper) throws -> PaintDocument {
        guard package.isDirectory, let files = package.fileWrappers,
            let json = files[Self.documentName]?.fileContents
        else { throw FileError.wrongFormat }

        // Check the version by itself first: the rest may have changed beyond recognition.
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(ProjectVersion.self, from: json) else {
            throw FileError.damaged(Self.documentName)
        }
        guard version.formatVersion <= Self.formatVersion else { throw FileError.newerVersion }
        guard let description = try? decoder.decode(ProjectDescription.self, from: json) else {
            throw FileError.damaged(Self.documentName)
        }
        guard description.canvas.size.isSupported else { throw FileError.tooLarge }

        let layersFolder = files[Self.layersName]?.isDirectory == true ? files[Self.layersName] : nil
        var read: [Layer.ID: (bitmap: Bitmap, file: FileWrapper)] = [:]
        let layers = try description.layers.map { entry -> Layer in
            guard let file = layersFolder?.fileWrappers?[Self.fileName(entry.id)],
                let data = file.fileContents
            else { throw FileError.damaged("the layer “\(entry.name)”") }
            let bitmap: Bitmap
            do {
                bitmap = try ImageFile.decode(data)
            } catch FileError.tooLarge {
                throw FileError.tooLarge
            } catch {
                throw FileError.damaged("the layer “\(entry.name)”")
            }
            read[entry.id] = (bitmap, file)
            return entry.layer(bitmap)
        }
        guard var document = PaintDocument(size: description.canvas.size, layers: layers) else {
            throw FileError.damaged(Self.documentName)
        }
        document.activate(description.activeLayer)
        saved = read
        return document
    }

    private static func fileName(_ id: Layer.ID) -> String { "\(id.uuidString).png" }
}

extension FileWrapper {
    /// The contents of a regular file. Asking a folder for them would crash.
    fileprivate var fileContents: Data? { isRegularFile ? regularFileContents : nil }
}

private struct ProjectVersion: Decodable {
    var formatVersion: Int
}

/// The contents of `document.json`.
private struct ProjectDescription: Codable {
    struct Canvas: Codable {
        var width: Int
        var height: Int
        var size: PixelSize { PixelSize(width: width, height: height) }
    }

    enum Kind: String, Codable {
        case raster
    }

    struct LayerEntry: Codable {
        var id: UUID
        var kind: Kind
        var name: String
        var x: Double
        var y: Double
        var scaleX: Double
        var scaleY: Double
        /// Radians, clockwise.
        var rotation: Double
        var resampling: String
        var opacity: Double
        var blendMode: String
        var isVisible: Bool
        var isLocked: Bool

        init(_ layer: Layer) {
            // JSON can't hold infinity or NaN, and refusing to save would be worse.
            func finite(_ value: Double, or other: Double) -> Double { value.isFinite ? value : other }
            let transform = layer.transform
            id = layer.id
            kind = .raster
            name = layer.name
            x = finite(transform.x, or: 0)
            y = finite(transform.y, or: 0)
            scaleX = finite(transform.scaleX, or: 1)
            scaleY = finite(transform.scaleY, or: 1)
            rotation = finite(transform.rotation, or: 0)
            resampling = transform.resampling.rawValue
            opacity = layer.opacity
            blendMode = layer.blendMode.rawValue
            isVisible = layer.isVisible
            isLocked = layer.isLocked
        }

        func layer(_ bitmap: Bitmap) -> Layer {
            Layer(
                id: id, name: name, content: .raster(bitmap),
                transform: LayerTransform(
                    x: x, y: y, scaleX: scaleX, scaleY: scaleY, rotation: rotation,
                    resampling: Resampling(rawValue: resampling) ?? .nearest),
                opacity: opacity, blendMode: BlendMode(rawValue: blendMode) ?? .normal,
                isVisible: isVisible, isLocked: isLocked)
        }
    }

    var formatVersion: Int
    var canvas: Canvas
    var activeLayer: UUID
    /// From bottom to top.
    var layers: [LayerEntry]

    init(_ document: PaintDocument) {
        formatVersion = ProjectFile.formatVersion
        canvas = Canvas(width: document.size.width, height: document.size.height)
        activeLayer = document.activeLayerID
        layers = document.layers.map(LayerEntry.init)
    }
}

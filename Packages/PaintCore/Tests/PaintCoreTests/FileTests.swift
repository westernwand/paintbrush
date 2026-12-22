// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import PaintCore

private let red = Pixel(red: 255, green: 0, blue: 0)
private let blue = Pixel(red: 0, green: 0, blue: 255)

/// Every valid combination of a colour value and an alpha value.
private func everyPixel() -> Bitmap {
    var bitmap = Bitmap(width: 256, height: 256)
    for a in 0..<256 {
        for c in 0...a {
            bitmap[c, a] = Pixel(
                premultipliedRed: UInt8(c), green: UInt8(a - c), blue: UInt8(c / 2), alpha: UInt8(a))
        }
    }
    return bitmap
}

private func sampleDocument() -> PaintDocument {
    var doc = PaintDocument(size: PixelSize(width: 40, height: 30))
    doc.add(Layer(
        name: "Ink “1” <&>\n🎨", content: .raster(everyPixel()),
        transform: LayerTransform(x: -7.25, y: 3, scaleX: -0.1, scaleY: 1 / 3, rotation: 0.7, resampling: .smooth),
        opacity: 0.3, blendMode: .softLight, isLocked: true))
    doc.add(Layer(
        name: "", content: .raster(Bitmap(width: 5, height: 6, fill: red)),
        transform: LayerTransform(x: 9, y: -2), blendMode: .colorDodge, isVisible: false))
    doc.activate(doc.layers[1].id)
    return doc
}

private func expectSimilar(_ a: Bitmap, _ b: Bitmap, within limit: Int, _ comment: Comment? = nil) {
    guard a.size == b.size else { Issue.record("Sizes differ"); return }
    var worst = 0
    for y in 0..<a.height {
        for x in 0..<a.width {
            let p = a[x, y], q = b[x, y]
            for (m, n) in [(p.r, q.r), (p.g, q.g), (p.b, q.b), (p.a, q.a)] {
                worst = max(worst, abs(Int(m) - Int(n)))
            }
        }
    }
    #expect(worst <= limit, comment)
}

// MARK: Flat images

@Test(arguments: [ImageFormat.png, .tiff])
func losslessFormatsKeepEveryPixel(format: ImageFormat) throws {
    let bitmap = everyPixel()
    let decoded = try ImageFile.decode(ImageFile.encode(bitmap, as: format))
    #expect(decoded == bitmap)
}

@Test(arguments: ImageFormat.allCases)
func everyFormatRoundTrips(format: ImageFormat) throws {
    var bitmap = Bitmap(width: 32, height: 16, fill: red)
    bitmap.fill(PixelRect(x: 16, y: 0, width: 16, height: 16), with: .clear)
    let data = try ImageFile.encode(bitmap, as: format)
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    #expect(CGImageSourceGetType(source) as String? == format.type.identifier)

    let decoded = try ImageFile.decode(data)
    #expect(decoded.size == bitmap.size)
    let solid = decoded[4, 8], empty = decoded[28, 8]
    #expect(solid.r > 245 && solid.g < 10 && solid.b < 10 && solid.a == 255)
    if format.supportsAlpha {
        #expect(empty.a < 10)
    } else {
        #expect(empty.r > 245 && empty.g > 245 && empty.a == 255, "clear areas turn white")
    }
}

@Test func exportingWithABackgroundRemovesTransparency() throws {
    let data = try ImageFile.encode(Bitmap(width: 2, height: 2), as: .png, background: blue)
    #expect(try ImageFile.decode(data) == Bitmap(width: 2, height: 2, fill: blue))
}

@Test func lowerQualityMakesSmallerFiles() throws {
    let low = try ImageFile.encode(everyPixel(), as: .jpeg, quality: 0.1)
    let high = try ImageFile.encode(everyPixel(), as: .jpeg, quality: 1)
    #expect(low.count < high.count / 2)
}

@Test(arguments: 1...8)
func photosAreTurnedUpright(orientation: Int) throws {
    // A red corner marks the top left of the stored image.
    var stored = Bitmap(width: 6, height: 4, fill: .white)
    stored[0, 0] = red
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 1, nil))
    CGImageDestinationAddImage(
        destination, stored.makeImage(), [kCGImagePropertyOrientation: orientation] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))

    let decoded = try ImageFile.decode(data as Data)
    let isTurned = orientation >= 5
    #expect(decoded.size == PixelSize(width: isTurned ? 4 : 6, height: isTurned ? 6 : 4))
    // Where the EXIF standard puts the stored top-left corner.
    let right = decoded.width - 1, bottom = decoded.height - 1
    let corner = [(0, 0), (right, 0), (right, bottom), (0, bottom), (0, 0), (right, 0), (right, bottom), (0, bottom)][orientation - 1]
    let p = decoded[corner.0, corner.1]
    #expect(p.r > 200 && p.g < 60, "orientation \(orientation)")
}

@Test func grayscaleAndOtherColorSpacesAreConverted() throws {
    let gray = try #require(CGContext(
        data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 2,
        space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!,
        bitmapInfo: CGImageAlphaInfo.none.rawValue))
    gray.setFillColor(gray: 1, alpha: 1)
    gray.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    #expect(Bitmap(gray.makeImage()!) == Bitmap(width: 2, height: 2, fill: .white))
}

@Test func unreadableImagesAreRefused() {
    #expect(throws: FileError.wrongFormat) { try ImageFile.decode(Data("hello".utf8)) }
    #expect(throws: FileError.wrongFormat) { try ImageFile.decode(Data()) }
}

// MARK: Projects

/// Writes a project to disk and reads it back, as the app will.
private func throughDisk(_ package: FileWrapper) throws -> FileWrapper {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).wpaint")
    defer { try? FileManager.default.removeItem(at: url) }
    try package.write(to: url, options: .atomic, originalContentsURL: nil)
    return try FileWrapper(url: url, options: .immediate)
}

@Test func projectsRoundTripExactly() throws {
    let doc = sampleDocument()
    let package = try throughDisk(ProjectFile().write(doc))
    #expect(try ProjectFile().read(package) == doc)
    let preview = try #require(package.fileWrappers?["preview.png"]?.regularFileContents)
    #expect(try ImageFile.decode(preview) == Compositor.flatten(doc))
}

@Test func savingAgainOnlyRewritesChangedLayers() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = folder.appending(path: "1.wpaint"), second = folder.appending(path: "2.wpaint")
    try ProjectFile().write(sampleDocument()).write(to: first, options: .withNameUpdating, originalContentsURL: nil)

    let file = ProjectFile()
    var doc = try file.read(FileWrapper(url: first, options: .immediate))
    let (changed, unchanged, removed) = (doc.layers[0].id, doc.layers[1].id, doc.layers[2].id)
    doc.update(changed) { $0.modifyBitmap { $0[0, 0] = red } }
    doc.update(unchanged) { $0.name = "Renamed" }
    doc.remove(removed)
    try file.write(doc).write(to: second, options: .withNameUpdating, originalContentsURL: first)

    func fileNumber(_ project: URL, _ id: UUID) throws -> Int {
        let path = project.appending(path: "layers/\(id.uuidString).png").path
        return try #require(try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? Int)
    }
    // Unchanged layers are links to the same file on disk.
    #expect(try fileNumber(first, unchanged) == fileNumber(second, unchanged))
    #expect(try fileNumber(first, changed) != fileNumber(second, changed))
    let names = try FileManager.default.contentsOfDirectory(atPath: second.appending(path: "layers").path)
    #expect(names.count == 2, "the removed layer's file is gone")
    #expect(try ProjectFile().read(FileWrapper(url: second, options: .immediate)) == doc)
}

/// A saved project with its `document.json` edited.
private func project(editing edit: (inout [String: Any]) -> Void) throws -> FileWrapper {
    let package = try ProjectFile().write(sampleDocument())
    let old = package.fileWrappers!["document.json"]!
    var json = try JSONSerialization.jsonObject(with: old.regularFileContents!) as! [String: Any]
    edit(&json)
    package.removeFileWrapper(old)
    package.addRegularFile(
        withContents: try JSONSerialization.data(withJSONObject: json), preferredFilename: "document.json")
    return package
}

@Test func projectsFromNewerVersionsAreRefused() throws {
    let newer = try project { $0 = ["formatVersion": 2, "somethingNew": true] }
    #expect(throws: FileError.newerVersion) { try ProjectFile().read(newer) }
}

@Test func damagedProjectsAreRefused() throws {
    #expect(throws: FileError.wrongFormat) {
        try ProjectFile().read(FileWrapper(regularFileWithContents: Data()))
    }
    #expect(throws: FileError.wrongFormat) {
        try ProjectFile().read(FileWrapper(directoryWithFileWrappers: [:]))
    }
    let damaged = FileError.damaged("document.json")
    #expect(throws: damaged) { try ProjectFile().read(project { $0["layers"] = [] }) }
    #expect(throws: damaged) { try ProjectFile().read(project { $0["layers"] = nil }) }
    #expect(throws: FileError.tooLarge) {
        try ProjectFile().read(project { $0["canvas"] = ["width": 1_000_000_000, "height": Int.max] })
    }
    let missing = try ProjectFile().write(PaintDocument(size: PixelSize(width: 1, height: 1)))
    missing.removeFileWrapper(missing.fileWrappers!["layers"]!)
    #expect(throws: FileError.damaged("the layer “Background”")) { try ProjectFile().read(missing) }
}

@Test func impossibleTransformsStillSave() throws {
    var doc = PaintDocument(size: PixelSize(width: 2, height: 2))
    doc.update(doc.activeLayerID) { $0.transform = LayerTransform(x: .nan, scaleX: .infinity) }
    let read = try ProjectFile().read(ProjectFile().write(doc))
    #expect(read.activeLayer.transform == .identity)
}

// MARK: OpenRaster

@Test func openRasterRoundTrip() throws {
    let doc = sampleDocument()
    let imported = try OpenRasterFile.read(OpenRasterFile.write(doc))
    #expect(imported.notes.isEmpty)
    let result = imported.document
    #expect(result.size == doc.size)
    #expect(result.layers.map(\.name) == doc.layers.map(\.name))
    #expect(result.layers.map(\.opacity) == doc.layers.map(\.opacity))
    #expect(result.layers.map(\.blendMode) == doc.layers.map(\.blendMode))
    #expect(result.layers.map(\.isVisible) == doc.layers.map(\.isVisible))
    #expect(result.layers[2].bitmap == doc.layers[2].bitmap)
    #expect(result.layers[2].transform == doc.layers[2].transform)
    // The rotated layer became plain pixels, so allow for rounding.
    expectSimilar(Compositor.flatten(result), Compositor.flatten(doc), within: 2)
}

@Test func openRasterFilesHaveTheRequiredParts() throws {
    let data = try OpenRasterFile.write(PaintDocument(size: PixelSize(width: 1000, height: 10)))
    // The type comes first and uncompressed, so that it sits at a fixed place.
    #expect(data[30..<54] == Data("mimetypeimage/openraster".utf8))
    let archive = try ZipArchive(data)
    let thumbnail = try ImageFile.decode(#require(try archive.contents(of: "Thumbnails/thumbnail.png")))
    #expect(thumbnail.size == PixelSize(width: 256, height: 3))
    let merged = try ImageFile.decode(#require(try archive.contents(of: "mergedimage.png")))
    #expect(merged == Bitmap(width: 1000, height: 10, fill: .white))
}

@Test func filesFromOtherAppsAndGroups() throws {
    let data = try #require(Data(base64Encoded: sampleOpenRaster, options: .ignoreUnknownCharacters))
    let imported = try OpenRasterFile.read(data)
    let layers = imported.document.layers
    #expect(layers.map(\.name) == ["Hue", "O2", "O1", "Faded", "In plain", "Top & café"])
    #expect(imported.notes == Set(OpenRasterFile.Note.allCases))

    let top = layers[5]
    #expect(top.transform == LayerTransform(x: 1, y: -1) && top.opacity == 0.5 && top.blendMode == .multiply)
    #expect(layers[4].isVisible == false, "its group was hidden")
    #expect(layers[3].opacity == 0.5)
    #expect(layers[3].bitmap[0, 0] == red && layers[3].bitmap[3, 2] == blue, "merged")
    #expect(layers[2].opacity == 0.25 && layers[1].opacity == 0.5, "multiplied by the group's")
    #expect(layers[0].blendMode == .normal)
}

@Test func damagedOpenRasterFilesNeverCrash() throws {
    let good = try #require(Data(base64Encoded: sampleOpenRaster, options: .ignoreUnknownCharacters))
    #expect(throws: FileError.wrongFormat) { try OpenRasterFile.read(Data()) }
    #expect(throws: FileError.wrongFormat) { try OpenRasterFile.read(ZipArchive.make([("a", Data())])) }
    for length in stride(from: 0, to: good.count, by: 7) {
        #expect(throws: (any Error).self) { try OpenRasterFile.read(good.prefix(length)) }
    }
    var random = SeededGenerator(state: 1)
    for _ in 0..<2000 {
        var bad = good
        for _ in 0..<Int.random(in: 1...4, using: &random) {
            bad[Int.random(in: 0..<bad.count, using: &random)] = .random(in: 0...255, using: &random)
        }
        _ = try? OpenRasterFile.read(bad)
    }
    // A slice whose indices don't start at zero.
    #expect(throws: Never.self) { try OpenRasterFile.read((Data([1, 2, 3]) + good).dropFirst(3)) }
}

@Test func deeplyNestedGroupsAreRefused() throws {
    let xml = "<image w=\"1\" h=\"1\">" + String(repeating: "<stack>", count: 50_000)
        + String(repeating: "</stack>", count: 50_000) + "</image>"
    let data = try ZipArchive.make([("mimetype", Data("image/openraster".utf8)), ("stack.xml", Data(xml.utf8))])
    #expect(throws: FileError.damaged("stack.xml")) { try OpenRasterFile.read(data) }
}

@Test func checksumMatchesTheStandard() {
    #expect(ZipArchive.checksum(Data("123456789".utf8)) == 0xcbf4_3926)
}

/// Made with Python's zipfile and zlib, with compressed files and nested groups.
private let sampleOpenRaster = """
    UEsDBBQAAAAAAAAAIQDHmvCMEAAAABAAAAAIAAAAbWltZXR5cGVpbWFnZS9vcGVucmFzdGVyUEsDBBQAAAAIAAAAIQBqzRla
    IAEAAJgCAAAJAAAAc3RhY2sueG1slZKxTsMwFEX3fsXTG8jUuKEgIYjTrYKpDIX91TGphWNbsVuaT+I7+DGCQW2aViAmezi+
    9zzb+WxXa9jKxitreJKlkwSkEbZUpuLJ03I+vklmxShXNVVyz+EknaRThDeOVwhrjlMsRpD7QOK120CuqZUNGKolx6V1cEG1
    uwNBLx/vCL4RHEsKxCh1pkLYccwQWo7jbrGOhArtV8c1grC1s14FObaOo99Wt/VGB+V0iyw2xc6fpkdNyiBslVcrpWPIWpWl
    NFgcGT0YcN/oQWUVVViRs8MU/ew5lbIc2B2nzrPT0dgAufxP5cJ15qC81RTirdMm2F8VFmcUjvmB0OJPoT59v5Gn+JknWncc
    Ozn9LEWwTT9ApB0dyX1jzuJPKz4BUEsDBBQAAAAIAAAAIQBmUccjRQAAAEoAAAAKAAAAZGF0YS9hLnBuZ+sM8HPn5ZLiYmBg
    4PX0cAkC0kwgzMEGJIu28aoAKUFPF8eQilvJP84f+CDfIpnAw+B+iv2n1LaPK4GSDJ6ufi7rnBKaAFBLAwQUAAAACAAAACEA
    CNhJkUYAAABKAAAACgAAAGRhdGEvYi5wbmfrDPBz5+WS4mJgYOD19HAJAtIsQMzMwQYkt3xZdwxICXq6OIZU3EpOSPjxX15U
    WIiBwYtV/CVbQvFioCSDp6ufyzqnhCYAUEsDBBQAAAAIAAAAIQDE95GTKgAAACkAAAAKAAAAZGF0YS9jLnN2Z7MpLktXqMjN
    ySu2VcooKSmw0tcvLy/XKzfWyy9K1zcyMDDQB6pQ0rcDAFBLAQIUAxQAAAAAAAAAIQDHmvCMEAAAABAAAAAIAAAAAAAAAAAA
    AACAAQAAAABtaW1ldHlwZVBLAQIUAxQAAAAIAAAAIQBqzRlaIAEAAJgCAAAJAAAAAAAAAAAAAACAATYAAABzdGFjay54bWxQ
    SwECFAMUAAAACAAAACEAZlHHI0UAAABKAAAACgAAAAAAAAAAAAAAgAF9AQAAZGF0YS9hLnBuZ1BLAQIUAxQAAAAIAAAAIQAI
    2EmRRgAAAEoAAAAKAAAAAAAAAAAAAACAAeoBAABkYXRhL2IucG5nUEsBAhQDFAAAAAgAAAAhAMT3kZMqAAAAKQAAAAoAAAAA
    AAAAAAAAAIABWAIAAGRhdGEvYy5zdmdQSwUGAAAAAAUABQAVAQAAqgIAAAAA
    """

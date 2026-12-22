// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import PaintCore
import UniformTypeIdentifiers

extension UTType {
    /// The app's own format. Declared in Info.plist.
    static let paintbrushProject = UTType(
        exportedAs: "io.github.westernwand.paintbrush.document", conformingTo: .package)
    static let openRaster = UTType(importedAs: "org.openraster.ora", conformingTo: .data)
}

/// A format that can be exported, but not kept as a project.
enum ExportFormat: CaseIterable {
    case png, jpeg, heic, tiff, gif, bmp, openRaster

    init?(fileExtension: String) {
        // Another app may have declared its own type for .ora, so don't rely on ours.
        if fileExtension.lowercased() == "ora" {
            self = .openRaster
            return
        }
        let type = UTType(filenameExtension: fileExtension)
        guard let format = Self.allCases.first(where: { $0.type == type }) else { return nil }
        self = format
    }

    var type: UTType { imageFormat?.type ?? .openRaster }

    /// Nil for formats that keep layers.
    var imageFormat: ImageFormat? {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        case .gif: .gif
        case .bmp: .bmp
        case .openRaster: nil
        }
    }

    func data(for document: PaintDocument) throws -> Data {
        if let imageFormat {
            try ImageFile.encode(Compositor.flatten(document), as: imageFormat)
        } else {
            try OpenRasterFile.write(document)
        }
    }
}

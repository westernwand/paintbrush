// Part of wpaint.
// SPDX-License-Identifier: GPL-3.0-or-later

import PaintCore
import UniformTypeIdentifiers

extension UTType {
    /// The app's own format. Declared in Info.plist.
    nonisolated static let wpaintProject = UTType(
        exportedAs: "io.github.westernwand.wpaint.document", conformingTo: .package)
    /// Everything macOS may call a `.wpaint` file. While version 0.1.0 (westernwand's
    /// Paintbrush) is still on the Mac, they can have the type that it declared.
    static var wpaintProjects: [UTType] {
        [.wpaintProject] + [UTType("io.github.westernwand.paintbrush.document")].compactMap(\.self)
    }
    static let openRaster = UTType(importedAs: "org.openraster.ora", conformingTo: .data)
}

/// A format that can be exported, but not kept as a project.
enum ExportFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic, tiff, gif, bmp, openRaster

    var id: Self { self }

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

    var name: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        case .gif: "GIF"
        case .bmp: "BMP"
        case .openRaster: "OpenRaster"
        }
    }
}

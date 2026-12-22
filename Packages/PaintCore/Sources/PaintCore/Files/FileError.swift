// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Why a file couldn't be read or written.
public enum FileError: Error, Equatable {
    /// The file isn't the kind it was opened as.
    case wrongFormat
    /// The file was saved by a newer version of the app.
    case newerVersion
    /// Part of the file is missing or unreadable. The text says which part.
    case damaged(String)
    /// The image has more pixels than the app can handle.
    case tooLarge
    /// macOS couldn't create the image data.
    case cannotEncode
}

extension FileError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .wrongFormat: "The file isn't in a format that Paintbrush can read."
        case .newerVersion: "The file was made by a newer version of Paintbrush."
        case .damaged(let part): "The file is damaged. Paintbrush couldn't read \(part)."
        case .tooLarge: "The image is too large for Paintbrush."
        case .cannotEncode: "The image couldn't be saved in this format."
        }
    }

    public var recoverySuggestion: String? {
        self == .newerVersion ? "Update Paintbrush, and then open the file again." : nil
    }
}

extension PixelSize {
    /// Whether the app will open or create an image this big. The limits keep a
    /// damaged file from asking for more memory than the Mac has.
    public var isSupported: Bool {
        (1...30_000).contains(width) && (1...30_000).contains(height)
            && width * height <= 1 << 28
    }
}

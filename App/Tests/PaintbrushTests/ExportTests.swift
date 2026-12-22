// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore
import Testing
@testable import Paintbrush

@Suite(.serialized)
struct ExportTests {
    /// Clear, with a red left half.
    private func makeContents() -> PaintDocument {
        var contents = PaintDocument(size: small, background: .clear)
        contents.draw { $0.fill(PixelRect(x: 0, y: 0, width: 20, height: 30), with: red); return $0.bounds }
        return contents
    }

    private func export(_ change: (ExportOptions) -> Void) throws -> Bitmap {
        let options = ExportOptions()
        change(options)
        return try ImageFile.decode(options.data(
            for: makeContents(), background: Pixel(red: 0, green: 0, blue: 255, alpha: 90)))
    }

    @Test func transparencyIsKeptOrFilled() throws {
        #expect(try export { $0.format = .png }[30, 5] == .clear)
        #expect(try export { $0.keepsTransparency = false }[30, 5] == .white)
        let filled = try export { $0.keepsTransparency = false; $0.fillsWithBackground = true }
        #expect(filled[30, 5] == Pixel(red: 0, green: 0, blue: 255), "solid, even if the color isn't")
        #expect(filled[5, 5] == red)
        #expect(try export { $0.format = .bmp }[30, 5] == .white)
    }

    @Test func qualityChangesTheFileSize() throws {
        var noise = PaintDocument(size: PixelSize(width: 200, height: 200))
        noise.draw { bitmap in
            for y in 0..<200 { for x in 0..<200 {
                bitmap[x, y] = Pixel(red: UInt8((x * 37 + y * 91) % 256), green: UInt8(x), blue: UInt8(y))
            } }
            return bitmap.bounds
        }
        for format in [ExportFormat.jpeg, .heic] {
            let options = ExportOptions()
            options.format = format
            options.quality = 1
            let best = try options.data(for: noise, background: .white).count
            options.quality = 0.1
            #expect(try options.data(for: noise, background: .white).count < best / 2, "\(format)")
        }
    }

    @Test func exportChoicesAreRemembered() {
        let name = "ExportTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = ExportOptions(defaults: defaults)
        #expect(first.format == .png && first.quality == 0.9 && first.keepsTransparency)
        first.format = .heic
        first.quality = 0.4
        first.keepsTransparency = false
        first.save(to: defaults)
        let second = ExportOptions(defaults: defaults)
        #expect(second.format == .heic && second.quality == 0.4 && !second.keepsTransparency)
    }

    /// Prints to a PDF file and returns it.
    private func print(_ bitmap: Bitmap, fits: Bool) throws -> CGPDFDocument {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let info = NSPrintInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = PrintView.operation(for: bitmap, info: info, title: "Test")
        PrintOptions.setFits(fits, on: operation.printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        #expect(operation.run())
        let provider = try #require(CGDataProvider(data: try Data(contentsOf: url) as CFData))
        return try #require(CGPDFDocument(provider))
    }

    @Test func printingFitsOnePageOrUsesSeveral() throws {
        _ = NSApplication.shared
        let wide = Bitmap(width: 2000, height: 900, fill: red)
        let fitted = try print(wide, fits: true)
        #expect(fitted.numberOfPages == 1)
        let page = try #require(fitted.page(at: 1)?.getBoxRect(.mediaBox))
        #expect(page.width > page.height || fitted.page(at: 1)?.rotationAngle != 0, "landscape")
        #expect(try print(wide, fits: false).numberOfPages > 1)
    }
}

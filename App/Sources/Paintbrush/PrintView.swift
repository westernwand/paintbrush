// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import PaintCore

/// The image on paper, at 72 pixels per inch before any scaling. Transparent areas show
/// the paper.
final class PrintView: NSView {
    private let image: CGImage

    init(_ bitmap: Bitmap) {
        image = bitmap.makeImage()
        super.init(frame: NSRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Keep small pixel art sharp when it is enlarged.
        context.interpolationQuality = .none
        context.draw(image, in: bounds)
    }

    static func operation(for bitmap: Bitmap, info: NSPrintInfo, title: String) -> NSPrintOperation {
        // Turn the paper to suit the image. The print window can still change it.
        info.orientation = bitmap.width > bitmap.height ? .landscape : .portrait
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        PrintOptions.setFits(UserDefaults.standard.object(forKey: PrintOptions.key) as? Bool ?? true, on: info)
        let operation = NSPrintOperation(view: PrintView(bitmap), printInfo: info)
        operation.jobTitle = title
        operation.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling, .showsPreview])
        operation.printPanel.addAccessoryController(PrintOptions())
        return operation
    }
}

/// The print window's own option: whether a large image is shrunk to fit on one page.
final class PrintOptions: NSViewController, @MainActor NSPrintPanelAccessorizing {
    static let key = "ScaleImageToFitPage"

    private var info: NSPrintInfo? { representedObject as? NSPrintInfo }

    /// Observed by the print window to update its preview.
    @objc dynamic var fits: Bool {
        get { info?.horizontalPagination == .fit }
        set {
            guard let info else { return }
            Self.setFits(newValue, on: info)
            UserDefaults.standard.set(newValue, forKey: Self.key)
        }
    }

    static func setFits(_ fits: Bool, on info: NSPrintInfo) {
        info.horizontalPagination = fits ? .fit : .automatic
        info.verticalPagination = fits ? .fit : .automatic
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        title = "Paintbrush"
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func loadView() {
        let box = NSButton(checkboxWithTitle: "Shrink image to fit one page", target: self, action: #selector(toggle))
        box.state = fits ? .on : .off
        box.setFrameOrigin(NSPoint(x: 20, y: 12))
        view = NSView(frame: NSRect(x: 0, y: 0, width: box.frame.width + 40, height: box.frame.height + 24))
        view.addSubview(box)
    }

    @objc private func toggle(_ sender: NSButton) { fits = sender.state == .on }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        [[.itemName: "Shrink to fit", .itemDescription: fits ? "On" : "Off"]]
    }

    func keyPathsForValuesAffectingPreview() -> Set<String> { ["fits"] }
}

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Paintbrush",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(path: "../Packages/PaintCore")
    ],
    targets: [
        .executableTarget(
            name: "Paintbrush",
            dependencies: ["PaintCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(
            name: "PaintbrushTests",
            dependencies: ["Paintbrush", "PaintCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)

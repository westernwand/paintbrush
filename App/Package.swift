// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "wpaint",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(path: "../Packages/PaintCore")
    ],
    targets: [
        .executableTarget(
            name: "wpaint",
            dependencies: ["PaintCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(
            name: "wpaintTests",
            dependencies: ["wpaint", "PaintCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PaintCore",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "PaintCore", targets: ["PaintCore"])
    ],
    targets: [
        .target(name: "PaintCore"),
        .testTarget(name: "PaintCoreTests", dependencies: ["PaintCore"]),
    ]
)

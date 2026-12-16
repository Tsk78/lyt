// swift-tools-version: 6.0
// Pure logic for the Mac app (colours, settings, later lyrics timing and the beat meter): no AppKit, so it's testable with `swift test`.
import PackageDescription

let package = Package(
    name: "LytCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "LytCore", targets: ["LytCore"])],
    targets: [
        .target(name: "LytCore"),
        .testTarget(name: "LytCoreTests", dependencies: ["LytCore"]),
    ]
)

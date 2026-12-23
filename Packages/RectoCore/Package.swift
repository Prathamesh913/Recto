// swift-tools-version: 6.0
//
// RectoCore — platform-agnostic models, content hashing, typography
// resolution, export formatters, deep links, backup manifest types and the
// durable file store. Imports Foundation only, so it builds and runs on the
// Linux host used to develop Recto with xtool.
import PackageDescription

let package = Package(
    name: "RectoCore",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "RectoCore", targets: ["RectoCore"]),
    ],
    targets: [
        .target(name: "RectoCore"),
        .testTarget(
            name: "RectoCoreTests",
            dependencies: ["RectoCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)

// swift-tools-version: 6.0
//
// Recto — local-first, bring-your-own-EPUB reader for iOS.
//
// This is an xtool SwiftPM package: the `Recto` library target is the app
// bundle built by `xtool dev build`. Platform-agnostic logic lives in
// `Packages/RectoCore` (foundation only, tested on Linux) and
// `Packages/RectoData` (GRDB/SQLite persistence, also tested on Linux).
// SwiftUI, UIKit and Readium live only in the app target.
import Foundation
import PackageDescription

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "Recto",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "Recto", targets: ["Recto"]),
    ],
    dependencies: [
        .package(path: "Packages/RectoCore"),
        .package(path: "Packages/RectoData"),
        .package(url: "https://github.com/readium/swift-toolkit.git", "3.9.0"..<"4.0.0"),
        .package(url: "https://github.com/readium/ZIPFoundation.git", from: "3.0.1"),
    ],
    targets: [
        .target(
            name: "CRectoCbzShrink",
            path: "Sources/CRectoCbzShrink",
            publicHeadersPath: "include",
            linkerSettings: [
                // Built from Blood/CbzShrink by `make blood-ios`.
                .unsafeFlags([
                    "-L", "\(packageRoot)/Blood/build/ios",
                    "-lcbz_shrink",
                ]),
            ]
        ),
        .target(
            name: "Recto",
            dependencies: [
                .product(name: "RectoCore", package: "RectoCore"),
                .product(name: "RectoData", package: "RectoData"),
                .product(name: "ReadiumShared", package: "swift-toolkit"),
                .product(name: "ReadiumStreamer", package: "swift-toolkit"),
                .product(name: "ReadiumNavigator", package: "swift-toolkit"),
                .product(name: "ReadiumZIPFoundation", package: "ZIPFoundation"),
                "CRectoCbzShrink",
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-platform_version",
                    "-Xlinker", "ios",
                    "-Xlinker", "17.0",
                    "-Xlinker", "27.0",
                ]),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)

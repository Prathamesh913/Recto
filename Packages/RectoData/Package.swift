// swift-tools-version: 6.0
//
// RectoData — GRDB/SQLite persistence, FTS5 search, repositories and the
// non-destructive backup merge. Platform-agnostic; tested on Linux.
import PackageDescription

let package = Package(
    name: "RectoData",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "RectoData", targets: ["RectoData"]),
    ],
    dependencies: [
        .package(path: "../RectoCore"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "RectoData",
            dependencies: [
                "RectoCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .testTarget(
            name: "RectoDataTests",
            dependencies: ["RectoData"]
        ),
    ],
    swiftLanguageModes: [.v5]
)

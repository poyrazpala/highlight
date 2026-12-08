// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HighlightCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HighlightCore",
            targets: ["HighlightCore"]
        )
    ],
    targets: [
        .target(
            name: "HighlightCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "HighlightCoreTests",
            dependencies: ["HighlightCore"]
        )
    ]
)

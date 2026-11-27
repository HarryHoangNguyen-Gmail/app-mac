// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MarkShot",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "MarkShot",
            path: "Sources",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)

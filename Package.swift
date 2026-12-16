// swift-tools-version: 5.7
// The swift-tools-version declares the minimum version of Swift required to build this package.

// Consumer manifest: the StreamPlayer library for SwiftPM users, plus the unit tests (`swift test`).
// Keep the library target in sync with streamplayer/native/Package.swift.

import PackageDescription

let package = Package(
    name: "StreamPlayer",
    platforms: [.iOS(.v14), .macOS(.v13)],
    products: [
        .library(
            name: "StreamPlayer",
            targets: ["StreamPlayer"]
        )
    ],
    targets: [
        .target(
            name: "StreamPlayer",
            path: "./streamplayer/native/StreamPlayer"
        ),
        .testTarget(
            name: "StreamPlayerTests",
            dependencies: ["StreamPlayer"],
            path: "streamplayer/native/Tests/StreamPlayerTests"
        )
    ]
)

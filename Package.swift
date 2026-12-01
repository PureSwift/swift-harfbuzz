// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "swift-harfbuzz",
    platforms: [
        .macOS(.v12),
    ],
    products: [
        .library(
            name: "HarfBuzzSwift",
            targets: ["HarfBuzzSwift"]
        ),
    ],
    targets: [
        // Raw C interop: exposes the HarfBuzz headers through a shim header and module map.
        .systemLibrary(
            name: "CHarfBuzz",
            pkgConfig: "harfbuzz",
            providers: [
                .brew(["harfbuzz"]),
                .apt(["libharfbuzz-dev"]),
            ]
        ),
        // Safe Swift wrapper.
        .target(
            name: "HarfBuzzSwift",
            dependencies: ["CHarfBuzz"]
        ),
        .testTarget(
            name: "HarfBuzzSwiftTests",
            dependencies: ["HarfBuzzSwift"],
            resources: [
                .copy("Resources"),
            ]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DwbnCapacitorVideoPlayer",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "DwbnCapacitorVideoPlayer",
            targets: ["CapacitorVideoPlayerPlugin"]),
        .library(
            name: "BrylsherbertCapacitorVideoPlayer",
            targets: ["CapacitorVideoPlayerPlugin"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ionic-team/capacitor.git", from: "9.0.0")
    ],
    targets: [
        .target(
            name: "CapacitorVideoPlayerPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor")
            ],
            path: "ios/Sources/CapacitorVideoPlayerPlugin",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]),
        .testTarget(
            name: "CapacitorVideoPlayerPluginTests",
            dependencies: ["CapacitorVideoPlayerPlugin"],
            path: "ios/Tests/CapacitorVideoPlayerPluginTests",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ])
    ]
)

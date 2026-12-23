// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "herald_flutter",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .library(name: "herald-flutter", targets: ["herald_flutter"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        .package(url: "https://github.com/Runherald/herald-ios", .upToNextMinor(from: "0.8.1")),
    ],
    targets: [
        .target(
            name: "herald_flutter",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "HeraldSDK", package: "herald-ios"),
                .product(name: "HeraldUI", package: "herald-ios"),
            ]
        )
    ]
)

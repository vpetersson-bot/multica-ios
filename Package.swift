// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MulticaKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "MulticaKit", targets: ["MulticaKit"])
    ],
    targets: [
        .target(
            name: "MulticaKit",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "MulticaKitTests",
            dependencies: ["MulticaKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

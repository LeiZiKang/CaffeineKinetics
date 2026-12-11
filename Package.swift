// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CaffeineKinetics",
    platforms: [
        .iOS(.v26),
        .watchOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "CaffeineKinetics",
            targets: ["CaffeineKinetics"]
        )
    ],
    targets: [
        .target(
            name: "CaffeineKinetics",
            path: "Sources/CaffeineKinetics"
        ),
        .testTarget(
            name: "CaffeineKineticsTests",
            dependencies: ["CaffeineKinetics"],
            path: "Tests/CaffeineKineticsTests"
        )
    ]
)

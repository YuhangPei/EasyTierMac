// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EasyTierMac",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "EasyTierMac", targets: ["EasyTierMac"]),
    ],
    targets: [
        .executableTarget(
            name: "EasyTierMac",
            path: "Sources/EasyTierMac"
        ),
    ]
)

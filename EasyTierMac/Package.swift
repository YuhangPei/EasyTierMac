// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EasyTierMac",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "EasyTierMac", targets: ["EasyTierMac"]),
        .executable(name: "EasyTierPrivilegedHelper", targets: ["EasyTierPrivilegedHelper"]),
    ],
    targets: [
        .executableTarget(
            name: "EasyTierMac",
            path: "Sources/EasyTierMac"
        ),
        .executableTarget(
            name: "EasyTierPrivilegedHelper",
            path: "Sources/EasyTierPrivilegedHelper"
        ),
    ]
)

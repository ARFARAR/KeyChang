// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyChang",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KeyChangCore"),
        .target(name: "KeyChangMac", dependencies: ["KeyChangCore"]),
        // D17: the only target with networking; it depends on none that sees keys.
        .target(name: "KeyChangUpdate"),
        .executableTarget(name: "KeyChang", dependencies: ["KeyChangMac", "KeyChangCore", "KeyChangUpdate"]),
    ]
)

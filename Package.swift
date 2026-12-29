// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyChang",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KeyChangCore"),
        .target(name: "KeyChangMac", dependencies: ["KeyChangCore"]),
        .executableTarget(name: "KeyChang", dependencies: ["KeyChangMac", "KeyChangCore"]),
    ]
)

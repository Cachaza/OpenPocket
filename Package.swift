// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OpenPocket", platforms: [.macOS(.v14)],
    products: [.library(name: "PocketKit", targets: ["PocketKit"]),
               .executable(name: "OpenPocket", targets: ["OpenPocket"]),
               .executable(name: "OpenPocketMCP", targets: ["OpenPocketMCP"])],
    targets: [
        .target(name: "PocketUSB", linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]),
        .target(name: "PocketKit", dependencies: ["PocketUSB"]),
        .target(name: "PocketMCP"),
        .executableTarget(name: "OpenPocketMCP", dependencies: ["PocketMCP"]),
        .executableTarget(name: "OpenPocket", dependencies: ["PocketKit", "PocketMCP"]),
        .testTarget(name: "PocketKitTests", dependencies: ["PocketKit", "OpenPocket", "PocketMCP"])
    ])

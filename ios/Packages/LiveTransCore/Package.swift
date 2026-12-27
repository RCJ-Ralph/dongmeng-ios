// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiveTransCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LiveTransCore", targets: ["LiveTransCore"]),
    ],
    targets: [
        .target(name: "LiveTransCore"),
        .testTarget(name: "LiveTransCoreTests", dependencies: ["LiveTransCore"], resources: [.process("Resources")]),
    ]
)

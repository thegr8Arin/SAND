// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "SAND", platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
    ],
    targets: [
        .executableTarget(
            name: "SAND", dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "SAND", resources: [.process("Resources")]),
        .testTarget(name: "SANDTests", dependencies: ["SAND"], path: "SANDTests")
    ]
)

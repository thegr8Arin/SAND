// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "SAND", platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SAND", path: "SAND", resources: [.process("Resources")]),
        .testTarget(name: "SANDTests", dependencies: ["SAND"], path: "SANDTests")
    ]
)

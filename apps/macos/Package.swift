// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Mappo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Mappo"),
        .testTarget(name: "MappoTests", dependencies: ["Mappo"])
    ]
)

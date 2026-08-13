// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MaClean",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MaClean")
    ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Vizor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Vizor", path: "Sources/Vizor")
    ]
)

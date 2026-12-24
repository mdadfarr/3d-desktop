// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Desktop3D",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Desktop3D",
            path: "Sources/Desktop3D",
            resources: [.copy("Wallpapers")]
        )
    ]
)

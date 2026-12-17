// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DragonStrapMac",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DragonStrapMac",
            path: "Sources/DragonStrapMac"
        )
    ]
)

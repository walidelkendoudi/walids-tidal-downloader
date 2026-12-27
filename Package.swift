// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TiddlMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TiddlMac", targets: ["TiddlMac"])
    ],
    targets: [
        .executableTarget(
            name: "TiddlMac",
            path: "Sources/TiddlMac"
        )
    ]
)

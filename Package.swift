// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FreeResize",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "FreeResize"
        )
    ]
)

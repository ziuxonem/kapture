// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Kapture",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Kapture", path: "Sources/Kapture")
    ],
    swiftLanguageModes: [.v5]
)

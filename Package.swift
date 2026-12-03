// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HDIExplorer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HDIKit"),
        .executableTarget(name: "HDIExplorer", dependencies: ["HDIKit"]),
        .executableTarget(name: "hdikit-selftest", dependencies: ["HDIKit"]),
    ]
)

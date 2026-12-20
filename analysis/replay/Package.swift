// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Replay",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../Packages/Core")],
    targets: [.executableTarget(name: "Replay", dependencies: ["Core"])]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Core", targets: ["Core"])],
    targets: [
        .target(name: "Core"),
        .testTarget(
            name: "CoreTests", dependencies: ["Core"],
            resources: [.copy("golden.csv"), .copy("plan-example.json"), .copy("fixtures")]
        ),
    ]
)

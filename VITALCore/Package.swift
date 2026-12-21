// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VITALCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "VITALCore", targets: ["VITALCore"])],
    targets: [
        .target(name: "VITALCore"),
        .testTarget(name: "VITALCoreTests", dependencies: ["VITALCore"])
    ]
)

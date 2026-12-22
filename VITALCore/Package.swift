// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VITALCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "VITALCore", targets: ["VITALCore"])],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "VITALCore", dependencies: ["CSQLite"]),
        .testTarget(name: "VITALCoreTests", dependencies: ["VITALCore"])
    ]
)

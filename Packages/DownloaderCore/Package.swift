// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "DownloaderCore", platforms: [.macOS(.v15)], products: [.library(name: "DownloaderCore", targets: ["DownloaderCore"])], targets: [.target(name: "ProcessBridge"), .target(name: "DownloaderCore", dependencies: ["ProcessBridge"]), .testTarget(name: "DownloaderCoreTests", dependencies: ["DownloaderCore"], resources: [.copy("Fixtures")])])

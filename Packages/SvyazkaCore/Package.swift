// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SvyazkaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SvyazkaCore", targets: ["SvyazkaCore"])],
    targets: [
        .target(name: "SvyazkaCore"),
        .testTarget(name: "SvyazkaCoreTests", dependencies: ["SvyazkaCore"]),
    ]
)

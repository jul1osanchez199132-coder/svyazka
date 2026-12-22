// swift-tools-version: 6.1
// This is a Skip (https://skip.dev) package.
import PackageDescription

let package = Package(
    name: "svyazka",
    defaultLocalization: "ru",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Svyazka", type: .dynamic, targets: ["Svyazka"]),
    ],
    dependencies: [
        .package(url: "https://github.com/skiptools/skip.git", from: "1.9.27"),
        .package(url: "https://github.com/skiptools/skip-fuse-ui.git", from: "1.14.1"),
        .package(url: "https://github.com/skiptools/skip-kit.git", from: "1.0.0"),
        .package(path: "Packages/SvyazkaCore"),
    ],
    targets: [
        .target(name: "Svyazka", dependencies: [
            .product(name: "SkipFuseUI", package: "skip-fuse-ui"),
            .product(name: "SkipKit", package: "skip-kit"),
            .product(name: "SvyazkaCore", package: "SvyazkaCore"),
        ], resources: [.process("Resources")], plugins: [.plugin(name: "skipstone", package: "skip")]),
    ],
    // The UI is written against Swift 5 concurrency checking; the core package is strict Swift 6.
    swiftLanguageModes: [.v5]
)

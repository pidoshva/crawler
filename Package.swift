// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "crawler",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "crawler", targets: ["crawler"]),
        .executable(name: "crawlerd", targets: ["crawlerd"]),
    ],
    targets: [
        // Pure simulation + config. No AppKit, so the CLI and the overlay share it.
        .target(name: "CrawlerKit"),
        // The desktop overlay: windows, Core Animation renderer, audio, menu bar.
        .executableTarget(name: "crawlerd", dependencies: ["CrawlerKit"]),
        // The terminal control panel and commands.
        .executableTarget(name: "crawler", dependencies: ["CrawlerKit"]),
        .testTarget(name: "CrawlerKitTests", dependencies: ["CrawlerKit"]),
    ]
)

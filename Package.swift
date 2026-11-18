// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClaudeBoss",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.99.0"),
    ],
    targets: [
        // Pure logic lives in BossCore so it is testable without AppKit.
        .target(name: "BossCore"),
        .executableTarget(
            name: "ClaudeBoss",
            dependencies: ["BossCore", .product(name: "SwiftTerm", package: "SwiftTerm")]
        ),
        .testTarget(name: "BossCoreTests", dependencies: ["BossCore"], resources: [.copy("Golden")]),
    ]
)

// swift-tools-version:6.0
// Live check of the Courier against the real claude binary: run ../check-courier.sh.
import PackageDescription

let package = Package(
    name: "check-courier",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.2")],
    targets: [
        .target(name: "BossCore"),   // symlink to the app's Sources/BossCore
        .executableTarget(name: "check-courier",
                          dependencies: ["BossCore", .product(name: "SwiftTerm", package: "SwiftTerm")]),
    ]
)

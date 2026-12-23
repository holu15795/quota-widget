// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuotaWidget",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "QuotaCore"),
        .executableTarget(name: "QuotaWidget", dependencies: ["QuotaCore"]),
        .testTarget(name: "QuotaCoreTests", dependencies: ["QuotaCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "QuotaWidgetTests", dependencies: ["QuotaWidget", "QuotaCore"]),
    ]
)

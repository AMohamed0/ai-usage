// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIUsage",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "UsageCore"),
        .target(name: "Providers", dependencies: ["UsageCore"]),
        .executableTarget(name: "AIUsage", dependencies: ["Providers", "UsageCore"]),
        .testTarget(name: "AIUsageTests", dependencies: ["AIUsage"]),
        .testTarget(name: "UsageCoreTests", dependencies: ["UsageCore"]),
        .testTarget(name: "ProviderTests", dependencies: ["Providers", "UsageCore"])
    ],
    swiftLanguageModes: [.v5]
)

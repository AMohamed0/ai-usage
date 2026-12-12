// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Clearance",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "UsageCore"),
        .target(name: "Providers", dependencies: ["UsageCore"]),
        .executableTarget(name: "Clearance", dependencies: ["Providers", "UsageCore"]),
        .testTarget(name: "ClearanceTests", dependencies: ["Clearance"]),
        .testTarget(name: "UsageCoreTests", dependencies: ["UsageCore"]),
        .testTarget(name: "ProviderTests", dependencies: ["Providers", "UsageCore"])
    ],
    swiftLanguageModes: [.v5]
)

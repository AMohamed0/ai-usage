// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AIUsage",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "UsageCore"),
        .target(name: "Providers", dependencies: ["UsageCore"]),
        .executableTarget(name: "AIUsage", dependencies: ["Providers", "UsageCore"]),
        .executableTarget(name: "Checks", dependencies: ["Providers", "UsageCore"],
                          path: "Tests", exclude: ["Fixtures", "install.py", "version.py"])
    ]
)

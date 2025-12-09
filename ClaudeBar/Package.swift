// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeBar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClaudeBar", targets: ["ClaudeBar"]),
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "ClaudeBar",
            dependencies: ["ClaudeBarCore"],
            path: "Sources/ClaudeBar"
        ),
        .target(
            name: "ClaudeBarCore",
            dependencies: [],
            path: "Sources/ClaudeBarCore"
        ),
    ]
)

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "vapor-plugin-claude-reset",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "ClaudeResetCore",
            targets: ["ClaudeResetCore"]
        ),
        .executable(
            name: "vapor-plugin-claude-reset",
            targets: ["VaporPluginClaudeReset"]
        ),
    ],
    targets: [
        .target(
            name: "ClaudeResetCore"
        ),
        .executableTarget(
            name: "VaporPluginClaudeReset",
            dependencies: ["ClaudeResetCore"]
        ),
        .testTarget(
            name: "ClaudeResetCoreTests",
            dependencies: ["ClaudeResetCore"]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RebeccAI",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RebeccAI", targets: ["RebeccAI"]),
        .library(name: "RebeccAICore", targets: ["RebeccAICore"]),
        .executable(name: "RebeccAICoreChecks", targets: ["RebeccAICoreChecks"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.7.3"),
    ],
    targets: [
        .target(name: "RebeccAICore", path: "Sources/RebeccAICore", plugins: ["ToolRegistryPlugin"]),
        .executableTarget(name: "ToolRegistryGenerator", path: "Sources/ToolRegistryGenerator"),
        .plugin(name: "ToolRegistryPlugin", capability: .buildTool(), dependencies: ["ToolRegistryGenerator"]),
        .executableTarget(
            name: "RebeccAI",
            dependencies: ["RebeccAICore", .product(name: "SwiftMath", package: "SwiftMath")],
            path: "Sources/RebeccAI"
        ),
        .executableTarget(
            name: "RebeccAICoreChecks",
            dependencies: ["RebeccAICore"],
            path: "Tests/RebeccAICoreChecks",
            plugins: ["ToolRegistryPlugin"]
        ),
    ]
)

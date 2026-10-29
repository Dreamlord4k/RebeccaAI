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
    targets: [
        .target(name: "RebeccAICore", path: "Sources/RebeccAICore"),
        .executableTarget(
            name: "RebeccAI",
            dependencies: ["RebeccAICore"],
            path: "Sources/RebeccAI"
        ),
        .executableTarget(
            name: "RebeccAICoreChecks",
            dependencies: ["RebeccAICore"],
            path: "Tests/RebeccAICoreChecks"
        ),
    ]
)

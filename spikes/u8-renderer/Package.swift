// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "U8RendererProbe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../.build/u8-swiftmath")],
    targets: [.executableTarget(name: "MathProbe", dependencies: [.product(name: "SwiftMath", package: "u8-swiftmath")], path: "swiftmath-probe")]
)

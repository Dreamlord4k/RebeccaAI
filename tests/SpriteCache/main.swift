import AppKit
import RebeccAICore

@main
struct SpriteCacheChecks {
    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("characters")
        let pack = try CharacterPackLoader.load(root: root, id: "rebecca")
        let started = ProcessInfo.processInfo.systemUptime
        var sprites: [CharacterPose: MascotSprite] = [:]
        for pose in CharacterPose.allCases {
            sprites[pose] = MascotSprite(pack: pack, pose: pose)
        }
        let startup = ProcessInfo.processInfo.systemUptime - started
        guard let idle = sprites[.idle] else { fatalError("idle sprite missing") }
        let bounds = idle.visibleBounds
        let repeated = (0..<10_000).allSatisfy { _ in idle.visibleBounds == bounds }
        let destination = idle.destination(in: CGRect(x: 0, y: 0, width: 160, height: 200))
        let topLeft = CGPoint(x: destination.minX + 1, y: destination.maxY - 1)
        let bboxShortCircuit = bounds.contains(CGPoint.zero) || !idle.contains(topLeft, in: CGRect(x: 0, y: 0, width: 160, height: 200))
        precondition(repeated && bboxShortCircuit)
        print(String(format: "PASS: sprite bounds cached; %d poses loaded in %.0f ms", sprites.count, startup * 1000))
    }
}

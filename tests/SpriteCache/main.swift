import AppKit
import RebeccAICore

@main
struct SpriteCacheChecks {
    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("characters")
        let pack = try CharacterPackLoader.load(root: root, id: "rebecca")
        let started = ProcessInfo.processInfo.systemUptime
        var sprites: [CharacterPose: MascotSpriteSet] = [:]
        for pose in CharacterPose.allCases {
            sprites[pose] = MascotSpriteSet(pack: pack, pose: pose)
            precondition(sprites[pose]?.frames.count == pack.manifest.sprites[pose.rawValue]?.frames)
        }
        let startup = ProcessInfo.processInfo.systemUptime - started
        guard let idle = sprites[.idle] else { fatalError("idle sprite missing") }
        let bounds = idle.visibleBounds
        let repeated = (0..<10_000).allSatisfy { _ in idle.visibleBounds == bounds }
        let destination = idle.frames[0].destination(in: CGRect(x: 0, y: 0, width: 160, height: 200))
        let topLeft = CGPoint(x: destination.minX + 1, y: destination.maxY - 1)
        let bboxShortCircuit = bounds.contains(CGPoint.zero) ||
            !idle.frames[0].contains(topLeft, in: CGRect(x: 0, y: 0, width: 160, height: 200))
        precondition(repeated && bboxShortCircuit)

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("sprite-frames-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let folder = temp.appendingPathComponent("frames")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sprites"), withIntermediateDirectories: true)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 32,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<32 {
            for x in 0..<64 {
                let color = x < 32 ? NSColor(calibratedRed: 0.2, green: 1, blue: 0.8, alpha: 1)
                                   : NSColor(calibratedRed: 1, green: 0.3, blue: 0.8, alpha: 1)
                bitmap.setColor(color, atX: x, y: y)
            }
        }
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent("sprites/frames.png"))
        let manifest = """
        {"schemaVersion":1,"id":"frames","displayName":"Frames",
         "palette":{"primary":"#5FFFD0","secondary":"#FF4FCB","danger":"#FF243E","background":"#101421"},
         "speechStyle":"Кратко","sprites":{"idle":{"file":"sprites/frames.png","frameWidth":32,"frameHeight":32,"frames":2,"fps":10}}}
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("{\"greeting\":{\"neutral\":[\"Привет\"]}}".utf8).write(to: folder.appendingPathComponent("phrases.json"))
        let framePack = try CharacterPackLoader.load(root: temp, id: "frames")
        guard let animated = MascotSpriteSet(pack: framePack, pose: .idle) else { fatalError("animated sprite missing") }
        precondition(animated.frames.count == 2 && animated.fps == 10)
        precondition(animated.frame(at: 0).index == 0)
        precondition(animated.frame(at: 0.15).index == 1)
        precondition(animated.frame(at: 0.25).index == 0)
        print(String(format: "PASS: sprite bounds cached; %d poses loaded in %.0f ms; 2-frame 10 fps sheet animated",
                     sprites.count, startup * 1000))
    }
}

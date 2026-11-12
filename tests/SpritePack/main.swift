import AppKit
import Foundation
import RebeccAICore

@main
struct SpritePackCheck {
    static func main() {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        guard let pack = try? CharacterPackLoader.load(root: root, id: "rebecca") else {
            fputs("FAIL: character pack did not load\n", stderr)
            exit(1)
        }
        for pose in CharacterPose.allCases {
            guard let set = MascotSpriteSet(pack: pack, pose: pose),
                  !set.frames.isEmpty, set.width > 0, set.height > 0 else {
                fputs("FAIL: sprite \(pose.rawValue) did not decode\n", stderr)
                exit(1)
            }
        }
        print("PASS: all character sprites decode")
    }
}

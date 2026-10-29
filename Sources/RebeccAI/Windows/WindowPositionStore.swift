import Foundation
import RebeccAICore

final class WindowPositionStore {
    private let file: URL
    private let legacyFile: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = support.appending(path: "RebeccAI/Native/window-state.json")
        legacyFile = support.appending(path: "rebeccai/window-state.json")
    }

    func load(primaryTopY: Double, windowHeight: Double) -> MascotPosition? {
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let saved = try JSONDecoder().decode(MascotPosition.self, from: Data(contentsOf: file))
                return saved.isValid ? saved : nil
            } catch {
                NSLog("Cannot read native mascot position: %@", error.localizedDescription)
                return nil
            }
        }
        guard let data = try? Data(contentsOf: legacyFile),
              let legacy = try? JSONDecoder().decode(LegacyPosition.self, from: data),
              legacy.x.isFinite, legacy.y.isFinite else { return nil }
        return MascotPositioning.fromLegacy(
            displayID: legacy.displayId,
            x: legacy.x,
            topY: legacy.y,
            primaryTopY: primaryTopY,
            windowHeight: windowHeight
        )
    }

    func save(_ position: MascotPosition) {
        guard position.isValid else { return }
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(position)
            try data.write(to: file, options: .atomic)
        } catch {
            NSLog("Cannot save mascot position: %@", error.localizedDescription)
        }
    }
}

private struct LegacyPosition: Decodable {
    let displayId: UInt32
    let x: Double
    let y: Double
}

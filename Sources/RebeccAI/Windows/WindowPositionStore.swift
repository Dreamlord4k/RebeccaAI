import Foundation
import RebeccAICore

final class WindowPositionStore {
    private let file: URL
    private let legacyFile: URL

    init() {
        file = AppStoragePaths.file("window-state.json")
        legacyFile = AppStoragePaths.support.appending(path: "rebeccai/window-state.json")
    }

    func load(primaryTopY: Double, windowHeight: Double) -> MascotPosition? {
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let saved = try JSONDecoder().decode(MascotPosition.self, from: Data(contentsOf: file))
                if saved.isValid { return saved }
            } catch {
                NSLog("Cannot read native mascot position: %@", error.localizedDescription)
            }
            // Keep the damaged native source and try the valid legacy position below.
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

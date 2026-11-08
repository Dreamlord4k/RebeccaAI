import CryptoKit
import Foundation

/// Status-only logger: never writes selection or translation text.
enum SpikeLog {
    private static let url: URL? = {
        if let path = ProcessInfo.processInfo.environment["S7_SPIKE_LOG"] {
            return URL(fileURLWithPath: path)
        }
        let bundle = Bundle.main.bundlePath
        guard bundle.hasSuffix(".app") else { return nil }
        return URL(fileURLWithPath: bundle).deletingLastPathComponent().appendingPathComponent("spike.log")
    }()

    static func line(_ text: String) {
        print(text)
        guard let url else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
        guard let data = "[\(stamp)] \(text)\n".data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

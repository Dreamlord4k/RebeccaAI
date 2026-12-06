import AppKit
import SwiftUI

@MainActor
enum RedesignSnapshots {
    static func write(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = RedesignGalleryModel()
        var records: [[String: Any]] = []
        for fixture in RedesignFixture.allCases {
            model.apply(fixture)
            let size = fixture.size
            let host = NSHostingView(rootView: RedesignFixtureView(model: model))
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
            for scale in [1, 2] {
                guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                    pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw SnapshotError.bitmap }
                bitmap.size = size
                host.cacheDisplay(in: host.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw SnapshotError.bitmap }
                let file = "\(fixture.frameID)-\(scale)x.png"
                try png.write(to: directory.appendingPathComponent(file))
                records.append(["fixture": fixture.rawValue, "frame": fixture.frameID, "file": file,
                                "width": bitmap.pixelsWide, "height": bitmap.pixelsHigh])
                // Save after each frame so an interrupted run preserves completed evidence.
                let data = try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
            }
            let accessibility = NativeAccessibilityAudit.nodes(in: host)
            let axData = try JSONSerialization.data(withJSONObject: accessibility, options: [.prettyPrinted, .sortedKeys])
            try axData.write(to: directory.appendingPathComponent("\(fixture.frameID)-accessibility.json"), options: .atomic)
            window.contentView = nil
        }
        print("PASS: \(records.count) native U10 gallery snapshots")
    }
    private enum SnapshotError: Error { case bitmap }
}

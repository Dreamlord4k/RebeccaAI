import AppKit
import SwiftUI

@main
struct TypographySnapshot {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let typography = InterfaceTypography.shared
        guard typography.isReady else {
            FileHandle.standardError.write(Data("FAIL: fonts unavailable: \(typography.loadErrors.joined(separator: " "))\n".utf8))
            exit(1)
        }
        let inputFont = typography.nsFont(16)
        guard inputFont.familyName == "Rubik", abs(inputFont.pointSize - 16) < 0.1 else {
            FileHandle.standardError.write(Data("FAIL: input font is \(inputFont.familyName ?? "?") \(inputFont.pointSize)\n".utf8))
            exit(1)
        }
        let directory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/u7.2", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("FAIL: cannot create snapshots: \(error)\n".utf8))
            exit(1)
        }
        for variant in InterfaceTypographyVariant.allCases {
            let renderer = ImageRenderer(content: TypographyPreviewCard(variant: variant))
            renderer.scale = 2
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("FAIL: cannot render variant \(variant.rawValue)\n".utf8))
                exit(1)
            }
            let target = directory.appendingPathComponent("typography-\(variant.rawValue).png")
            do {
                try png.write(to: target)
                print("PASS: typography \(variant.shortTitle) -> \(target.path) (\(bitmap.pixelsWide)×\(bitmap.pixelsHigh))")
            } catch {
                FileHandle.standardError.write(Data("FAIL: cannot write \(target.path): \(error)\n".utf8))
                exit(1)
            }
        }
    }
}

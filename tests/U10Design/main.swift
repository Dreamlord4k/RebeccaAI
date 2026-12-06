import AppKit
import RebeccAICore
import SwiftUI

@main
struct DesignChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        if CommandLine.arguments.contains("--font-fallback") {
            precondition(abs(InterfaceTypography.shared.nsFont(15).pointSize - 15) < 0.01)
            precondition(abs(InterfaceTypography.shared.monoNSFont(10).pointSize - 10) < 0.01)
            let renderer = ImageRenderer(content: ComponentGallery().frame(width: 760, height: 600))
            renderer.scale = 1
            guard let image = renderer.nsImage else { preconditionFailure("fallback component render") }
            precondition(image.size == CGSize(width: 760, height: 600))
            print("PASS: missing font files retain point sizes and component canvas dimensions")
            return
        }
        let tokens = DesignTokens.current
        let readable=NSColor(tokens.legibleDim(over:tokens.color("color.surface.raised"))).usingColorSpace(.sRGB)!
        let secondary=NSColor(tokens.color("color.text.secondary")).usingColorSpace(.sRGB)!
        precondition(abs(readable.redComponent-secondary.redComponent)<0.001)
        let generic=Set(PixelMarkState.allCases.compactMap { PixelMarkRenderer.fallback(state:$0).tiffRepresentation })
        precondition(generic.count == 4,"pack-neutral states must remain distinct without motion")
        precondition(tokens.size("windows.chat.size") == CGSize(width: 420, height: 720))
        precondition(tokens.size("windows.telemetry.size") == CGSize(width: 320, height: 320))
        precondition(tokens.number("type.technical.minimum") == 10)
        precondition(tokens.rowHeight("chat", "composer") == 88)
        precondition(tokens.rowHeight("chat", "thread") == 580)
        precondition((tokens.value("windows.chat.removed") as? [String])?.contains("foot") == true)
        do {
            _ = try DesignTokens(data: Data("{\"meta\":{\"version\":7}}".utf8))
            preconditionFailure("unsupported token version accepted")
        } catch DesignTokenError.unsupportedVersion {}
        precondition(Redesign.isEnabled(arguments: ["app", "--ui-redesign"]))
        precondition(Redesign.isEnabled(arguments: ["app", "--ui-gallery", "--redesign"]))
        precondition(!Redesign.isEnabled(arguments: ["app"]))
        let alternate = try JSONDecoder().decode(CharacterPalette.self, from: Data(##"{"primary":"#FF0000","secondary":"#FFFFFF","danger":"#FFFFFF","background":"#FFFFFF"}"##.utf8))
        let normal = NSColor(InterfaceTheme(palette: nil).primary).usingColorSpace(.sRGB)!
        let other = NSColor(InterfaceTheme(palette: alternate).primary).usingColorSpace(.sRGB)!
        precondition(abs(normal.redComponent - other.redComponent) < 0.001)
        precondition(abs(normal.redComponent - 79.0/255) < 0.001)
        precondition(InterfaceTypography.shared.nsFont(15, weight: 600).familyName == "Golos Text")
        precondition(InterfaceTypography.shared.monoNSFont(10).familyName == "JetBrains Mono")
        let pack = root.appendingPathComponent("characters/rebecca")
        var images = Set<Data>()
        for state in PixelMarkState.allCases {
            guard let image = PixelMarkRenderer.image(directory: pack, state: state), let data = image.tiffRepresentation else {
                preconditionFailure("mark state unavailable")
            }
            images.insert(data)
        }
        precondition(images.count == 4, "mark states are visually identical")
        precondition(PixelMarkRenderer.image(directory: root.appendingPathComponent("missing-pack"), state: .idle) == nil)
        let bounds = CGRect(x: 0, y: 0, width: 340, height: 100)
        for mine in [false, true] {
            let shape = BubbleShape(mine: mine).path(in: bounds)
            precondition(shape.contains(CGPoint(x: 170, y: 4)), "bubble top cuts through text")
            precondition(shape.contains(CGPoint(x: 170, y: 96)), "bubble bottom cuts through text")
        }
        let output = root.appendingPathComponent(".build/u10/components")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for scale in [1.0, 2.0] {
            let renderer = ImageRenderer(content: ComponentGallery(packRoot: pack).frame(width: 760, height: 600))
            renderer.scale = scale
            guard let image = renderer.nsImage, let data = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) else {
                preconditionFailure("component render failed")
            }
            precondition(bitmap.pixelsWide == Int(760 * scale) && bitmap.pixelsHigh == Int(600 * scale))
            try png.write(to: output.appendingPathComponent("components-\(Int(scale))x.png"))
        }
        print("PASS: U10 tokens/version/flags, palette independence, fonts, 4 distinct marks, missing pack and 1x/2x components")
    }
}

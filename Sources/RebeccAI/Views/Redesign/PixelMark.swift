import AppKit
import SwiftUI

enum PixelMarkState: String, CaseIterable { case idle, thinking, writing, busy }

@MainActor
enum PixelMarkRenderer {
    private static var cache: [String: NSImage] = [:]
    static func fallback(state:PixelMarkState)->NSImage {
        let key="generic:\(state.rawValue)"
        if let image=cache[key] { return image }
        let color=NSColor(DesignTokens.current.color("color.accent.teal"))
        let image=NSImage(size:CGSize(width:24,height:24),flipped:false) { _ in
            color.setFill()
            let blocks:[CGRect]
            switch state {
            case .idle: blocks=[CGRect(x:3,y:3,width:6,height:6),CGRect(x:15,y:3,width:6,height:6),CGRect(x:9,y:9,width:6,height:6),CGRect(x:3,y:15,width:6,height:6),CGRect(x:15,y:15,width:6,height:6)]
            case .thinking: blocks=[CGRect(x:3,y:3,width:18,height:3),CGRect(x:3,y:18,width:18,height:3),CGRect(x:3,y:6,width:3,height:12),CGRect(x:18,y:6,width:3,height:12)]
            case .writing: blocks=[CGRect(x:3,y:3,width:12,height:3),CGRect(x:3,y:9,width:18,height:3),CGRect(x:3,y:15,width:18,height:3),CGRect(x:18,y:3,width:3,height:3)]
            case .busy: blocks=[CGRect(x:3,y:3,width:6,height:18),CGRect(x:15,y:3,width:6,height:18)]
            }
            for block in blocks { NSBezierPath(rect:block).fill() }
            return true
        }
        cache[key]=image;return image
    }
    static func image(directory: URL, state: PixelMarkState) -> NSImage? {
        let url = directory.appendingPathComponent("ui/mark.png")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber, size.intValue <= 1_048_576 else { return nil }
        let key = "\(url.path):\(attributes[.modificationDate] ?? ""):\(state.rawValue)"
        if let image = cache[key] { return image }
        guard let source = NSImage(contentsOf: url),
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width <= 2048, cg.height <= 2048,
              let context = CGContext(data: nil, width: cg.width, height: cg.height,
                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        context.draw(cg, in: bounds)
        if state != .idle {
            guard let data = try? Data(contentsOf: DesignTokens.resource("mark-states.json")),
                  let specification = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let states = specification["states"] as? [String: [String: Any]],
                  let operations = states[state.rawValue]?["operations"] as? [[String: Any]],
                  let size = specification["coordinateSpace"] as? [Double], size.count == 2 else { return nil }
            for operation in operations {
                guard let r = operation["rect"] as? [Double], r.count == 4 else { return nil }
                let rect = CGRect(x: r[0] / size[0] * bounds.width,
                    y: bounds.height - (r[1] + r[3]) / size[1] * bounds.height,
                    width: r[2] / size[0] * bounds.width, height: r[3] / size[1] * bounds.height)
                if operation["operation"] as? String == "clear" { context.clear(rect) }
                else if let hex = operation["color"] as? String {
                    context.saveGState()
                    context.clip(to: bounds, mask: cg)
                    context.setFillColor(NSColor(DesignTokens.color(hex: hex)).cgColor)
                    context.fill(rect)
                    context.restoreGState()
                }
            }
        }
        guard let final = context.makeImage() else { return nil }
        let image = NSImage(cgImage: final, size: source.size)
        if cache.count >= 32 { cache.removeAll() }
        cache[key] = image
        return image
    }
}

struct PixelMark: View {
    var directory: URL?
    var state: PixelMarkState = .idle
    var size: CGFloat = 20
    var body: some View {
        Group {
            if let directory, let image = PixelMarkRenderer.image(directory: directory, state: state) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                // A pack-neutral glyph remains usable when a pack has no optional UI mark.
                Image(nsImage:PixelMarkRenderer.fallback(state:state)).resizable().interpolation(.none).scaledToFit()
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

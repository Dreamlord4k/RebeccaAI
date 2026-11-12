import AppKit
import ImageIO
import RebeccAICore

struct MascotSprite {
    let frame: CGImage
    let image: NSImage
    let bitmap: NSBitmapImageRep
    let width: Int
    let height: Int
    let visibleBounds: CGRect

    init?(pack: CharacterPack, pose: CharacterPose) {
        guard let sprite = pack.manifest.sprites[pose.rawValue], let url = pack.spriteURL(for: pose),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = (metadata[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (metadata[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (1...4096).contains(w), (1...4096).contains(h),
              w == sprite.frameWidth * sprite.frames, h == sprite.frameHeight,
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let frame = sheet.cropping(to: CGRect(x: 0, y: 0, width: sprite.frameWidth, height: sprite.frameHeight)) else { return nil }
        self.init(frame: frame)
    }

    init(frame: CGImage) {
        self.frame = frame
        width = frame.width; height = frame.height
        bitmap = NSBitmapImageRep(cgImage: frame)
        image = NSImage(cgImage: frame, size: NSSize(width: width, height: height))
        visibleBounds = Self.computeVisibleBounds(bitmap: bitmap, width: width, height: height)
    }

    private static func computeVisibleBounds(bitmap: NSBitmapImageRep, width: Int, height: Int) -> CGRect {
        guard bitmap.hasAlpha, bitmap.bitsPerSample == 8, !bitmap.isPlanar, let data = bitmap.bitmapData else {
            return CGRect(x: 0, y: 0, width: width, height: height)
        }
        let samples = bitmap.samplesPerPixel
        let alphaOffset = bitmap.bitmapFormat.contains(.alphaFirst) ? 0 : samples - 1
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * bitmap.bytesPerRow
            for x in 0..<width where data[row + x * samples + alphaOffset] > 16 {
                minX = min(minX, x); minY = min(minY, y); maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return .null }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    func cropped(to rect: CGRect) -> MascotSprite? {
        guard let cropped = frame.cropping(to: rect) else { return nil }
        let scale = min(1, 320.0 / Double(cropped.width), 400.0 / Double(cropped.height))
        let targetWidth = max(1, Int((Double(cropped.width) * scale).rounded()))
        let targetHeight = max(1, Int((Double(cropped.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: targetWidth, height: targetHeight,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        guard let cached = context.makeImage() else { return nil }
        return MascotSprite(frame: cached)
    }

    func styled(glow: NSColor, danger: NSColor, stress: Int) -> NSImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.interpolationQuality = .none
        context.draw(frame, in: rect)
        context.saveGState()
        context.clip(to: rect, mask: frame)
        if stress > 0 {
            context.setFillColor(danger.withAlphaComponent(CGFloat(stress) * 0.025).cgColor)
            context.fill(rect)
        }
        context.setStrokeColor(glow.withAlphaComponent(0.05).cgColor)
        context.setLineWidth(CGFloat(height) / 400)
        var y = CGFloat(height) * 0.015
        while y < CGFloat(height) {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: width, y: Int(y)))
            y += CGFloat(height) / 40
        }
        context.strokePath()
        context.restoreGState()
        guard let result = context.makeImage() else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: width, height: height))
    }

    func destination(in bounds: NSRect) -> NSRect {
        let scale = min(bounds.width / CGFloat(width), bounds.height / CGFloat(height))
        let size = NSSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
        return NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    func contains(_ point: NSPoint, in bounds: NSRect) -> Bool {
        guard let pixel = SpriteHitTesting.pixel(at: point, in: destination(in: bounds), width: width, height: height) else { return false }
        guard visibleBounds.contains(CGPoint(x: pixel.x, y: pixel.y)) else { return false }
        guard let color = bitmap.colorAt(x: pixel.x, y: pixel.y) else { return false }
        return SpriteHitTesting.isInteractive(alpha: color.alphaComponent)
    }
}

struct MascotSpriteSet {
    let frames: [MascotSprite]
    let fps: Int

    init(frames: [MascotSprite], fps: Int) {
        self.frames = frames
        self.fps = max(1, fps)
    }

    init?(pack: CharacterPack, pose: CharacterPose) {
        guard let sprite = pack.manifest.sprites[pose.rawValue], let url = pack.spriteURL(for: pose),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = (metadata[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (metadata[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (1...4096).contains(w), (1...4096).contains(h),
              w == sprite.frameWidth * sprite.frames, h == sprite.frameHeight,
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var frames: [MascotSprite] = []
        for index in 0..<sprite.frames {
            let rect = CGRect(x: index * sprite.frameWidth, y: 0,
                              width: sprite.frameWidth, height: sprite.frameHeight)
            guard let frame = sheet.cropping(to: rect) else { return nil }
            frames.append(MascotSprite(frame: frame))
        }
        self.init(frames: frames, fps: sprite.fps)
    }

    var width: Int { frames.first?.width ?? 0 }
    var height: Int { frames.first?.height ?? 0 }
    var visibleBounds: CGRect {
        frames.reduce(CGRect.null) { $0.union($1.visibleBounds) }
    }

    func frame(at time: TimeInterval) -> (index: Int, sprite: MascotSprite) {
        guard frames.count > 1, fps > 1, time.isFinite else { return (0, frames[0]) }
        let index = Int((max(0, time) * Double(fps)).rounded(.down)) % frames.count
        return (index, frames[index])
    }

    func cropped(to rect: CGRect) -> MascotSpriteSet? {
        let cropped = frames.compactMap { $0.cropped(to: rect) }
        guard cropped.count == frames.count else { return nil }
        return MascotSpriteSet(frames: cropped, fps: fps)
    }
}

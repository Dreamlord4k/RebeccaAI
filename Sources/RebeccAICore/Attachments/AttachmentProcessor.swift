import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Local, bounded processing for chat attachments. No network and no external
/// converter is used. Unsupported formats are rejected before the model call.
public enum AttachmentProcessor {
    public static func load(url: URL, limits: AttachmentLimits = AttachmentLimits()) throws -> ChatAttachment {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { throw AttachmentError.corrupted("это не обычный файл") }
        let size = values?.fileSize ?? 0
        guard size > 0 else { throw AttachmentError.empty }
        guard size <= max(limits.maxTotalBytes, limits.maxImageBytes, limits.maxAudioBytes, limits.maxTextBytes) else {
            throw AttachmentError.tooLarge
        }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return try load(data: data, displayName: url.lastPathComponent, limits: limits)
    }

    public static func load(data: Data, displayName: String,
                            limits: AttachmentLimits = AttachmentLimits()) throws -> ChatAttachment {
        guard !data.isEmpty else { throw AttachmentError.empty }
        guard data.count <= limits.maxImageBytes || data.count <= limits.maxAudioBytes || data.count <= limits.maxTextBytes else {
            throw AttachmentError.tooLarge
        }
        if isPDF(data) {
            throw AttachmentError.unsupportedFormat("PDF: нужно локальное извлечение текста, оно пока не поддержано")
        }
        if isZIP(data) {
            throw AttachmentError.unsupportedFormat("офисный ZIP-контейнер: локальное извлечение не поддержано")
        }
        if isOLE(data) {
            throw AttachmentError.unsupportedFormat("старый офисный формат: локальное извлечение не поддержано")
        }
        if isPNG(data) || isJPEG(data) || isGIF(data) || isHEIC(data) {
            return try imageAttachment(data, displayName: displayName, limits: limits)
        }
        if isWAV(data) || isAIFF(data) || isMP3(data) || isM4A(data) {
            return try audioAttachment(data, displayName: displayName, limits: limits)
        }
        if isText(data) {
            return try textAttachment(data, displayName: displayName, limits: limits)
        }
        throw AttachmentError.unsupportedFormat("файл не является изображением, аудио или текстом")
    }

    // MARK: - Images

    private static func imageAttachment(_ data: Data, displayName: String,
                                        limits: AttachmentLimits) throws -> ChatAttachment {
        guard data.count <= limits.maxImageBytes else { throw AttachmentError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { throw AttachmentError.corrupted("повреждённое изображение") }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard width > 0, height > 0 else { throw AttachmentError.corrupted("не удалось определить размер изображения") }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), limits.maxImageDimension),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AttachmentError.corrupted("не удалось декодировать изображение")
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw AttachmentError.corrupted("не удалось подготовить PNG")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw AttachmentError.corrupted("не удалось сохранить PNG") }
        return ChatAttachment(kind: .image, displayName: displayName, mimeType: "image/png",
                              byteCount: output.length, data: output as Data)
    }

    // MARK: - Audio

    private static func audioAttachment(_ data: Data, displayName: String,
                                        limits: AttachmentLimits) throws -> ChatAttachment {
        guard data.count <= limits.maxAudioBytes else { throw AttachmentError.tooLarge }
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("rebeccai-audio-\(UUID().uuidString).\(fileExtension(for: data))")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try data.write(to: temporary, options: .atomic)
            let file = try AVAudioFile(forReading: temporary)
            let duration = Double(file.length) / file.processingFormat.sampleRate
            guard duration > 0, duration <= limits.maxAudioSeconds else { throw AttachmentError.tooLarge }
            let wav = try normalizeAudio(file)
            return ChatAttachment(kind: .audio, displayName: displayName, mimeType: "audio/wav",
                                  byteCount: wav.count, data: wav, durationSeconds: duration)
        } catch let error as AttachmentError {
            throw error
        } catch {
            throw AttachmentError.corrupted("аудио не декодируется")
        }
    }

    private static func normalizeAudio(_ file: AVAudioFile) throws -> Data {
        let inputFormat = file.processingFormat
        guard file.length > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                         channels: 1, interleaved: true) else {
            throw AttachmentError.corrupted("неподдерживаемый аудиоформат")
        }
        guard let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AttachmentError.corrupted("не удалось выделить аудиобуфер")
        }
        try file.read(into: input)
        guard input.frameLength > 0 else { throw AttachmentError.empty }
        guard let converter = AVAudioConverter(from: inputFormat, to: target) else {
            throw AttachmentError.corrupted("не удалось создать конвертер аудио")
        }
        let capacity = AVAudioFrameCount(Double(input.frameLength) * target.sampleRate / inputFormat.sampleRate + 2048)
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw AttachmentError.corrupted("не удалось выделить аудиобуфер")
        }
        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return input
        }
        guard status != .error, conversionError == nil, output.frameLength > 0,
              let samples = output.int16ChannelData?.pointee else {
            throw AttachmentError.corrupted("не удалось преобразовать аудио")
        }
        let frameCount = Int(output.frameLength)
        let pcm = Data(bytes: samples, count: frameCount * MemoryLayout<Int16>.size)
        return wavData(pcm: pcm)
    }

    private static func wavData(pcm: Data) -> Data {
        var data = Data()
        func append(_ value: UInt32) { var little = value.littleEndian; withUnsafeBytes(of: &little) { data.append(contentsOf: $0) } }
        func append(_ value: UInt16) { var little = value.littleEndian; withUnsafeBytes(of: &little) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(16_000))
        append(UInt32(32_000)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    // MARK: - Text

    private static func textAttachment(_ data: Data, displayName: String,
                                       limits: AttachmentLimits) throws -> ChatAttachment {
        guard data.count <= limits.maxTextBytes else { throw AttachmentError.tooLarge }
        guard let text = decodeText(data) else { throw AttachmentError.unsupportedFormat("невалидный текст") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AttachmentError.empty }
        guard trimmed.count <= limits.maxTextCharacters else { throw AttachmentError.tooLong }
        let ext = URL(fileURLWithPath: displayName).pathExtension.lowercased()
        let mime = ["md": "text/markdown", "csv": "text/csv", "json": "application/json"].first { $0.key == ext }?.value ?? "text/plain"
        return ChatAttachment(kind: .text, displayName: displayName, mimeType: mime,
                              byteCount: data.count, text: trimmed)
    }

    private static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if data.contains(0) { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func isText(_ data: Data) -> Bool {
        decodeText(data) != nil
    }

    // MARK: - Signatures

    private static func isPNG(_ data: Data) -> Bool { data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) }
    private static func isJPEG(_ data: Data) -> Bool { data.starts(with: [0xFF, 0xD8, 0xFF]) }
    private static func isGIF(_ data: Data) -> Bool { data.starts(with: Array("GIF87a".utf8)) || data.starts(with: Array("GIF89a".utf8)) }
    private static func isHEIC(_ data: Data) -> Bool {
        guard data.count >= 12, data[4..<8] == Data("ftyp".utf8) else { return false }
        let brand = String(decoding: data[8..<12], as: UTF8.self).lowercased()
        return ["heic", "heix", "heif", "mif1", "msf1"].contains(brand)
    }
    private static func isWAV(_ data: Data) -> Bool { data.count >= 12 && data[0..<4] == Data("RIFF".utf8) && data[8..<12] == Data("WAVE".utf8) }
    private static func isAIFF(_ data: Data) -> Bool { data.count >= 12 && data[0..<4] == Data("FORM".utf8) && (data[8..<12] == Data("AIFF".utf8) || data[8..<12] == Data("AIFC".utf8)) }
    private static func isMP3(_ data: Data) -> Bool { data.starts(with: Array("ID3".utf8)) || (data.count > 1 && data[0] == 0xFF && data[1] & 0xE0 == 0xE0) }
    private static func isM4A(_ data: Data) -> Bool {
        guard data.count >= 12, data[4..<8] == Data("ftyp".utf8) else { return false }
        let brand = String(decoding: data[8..<12], as: UTF8.self).lowercased()
        return ["m4a ", "mp42", "isom", "iso2"].contains(brand)
    }
    private static func isPDF(_ data: Data) -> Bool { data.starts(with: Array("%PDF-".utf8)) }
    private static func isZIP(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 0x03, 0x04]) }
    private static func isOLE(_ data: Data) -> Bool { data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) }

    private static func fileExtension(for data: Data) -> String {
        if isWAV(data) { return "wav" }
        if isAIFF(data) { return "aiff" }
        if isMP3(data) { return "mp3" }
        if isM4A(data) { return "m4a" }
        return "audio"
    }
}

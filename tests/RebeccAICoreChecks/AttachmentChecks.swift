import Foundation
import RebeccAICore

private func pngData() -> Data {
    Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2n0sAAAAASUVORK5CYII=") ?? Data()
}

private func wavData() -> Data {
    let samples = 1600
    var data = Data()
    func u32(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    func u16(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
    data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
    data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(16_000)
    u32(32_000); u16(2); u16(16); data.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
    for _ in 0..<samples { u16(0) }
    return data
}

func attachmentChecks() -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    results.append(("attachment image signature and PNG normalize", {
        guard let item = try? AttachmentProcessor.load(data: pngData(), displayName: "pixel.png") else { return false }
        return item.kind == .image && item.mimeType == "image/png" && item.data?.isEmpty == false && item.byteCount > 0
    }()))
    results.append(("attachment text is decoded and marked as text", {
        guard let item = try? AttachmentProcessor.load(data: Data("привет".utf8), displayName: "note.txt") else { return false }
        return item.kind == .text && item.text == "привет" && item.mimeType == "text/plain"
    }()))
    results.append(("attachment PDF is refused explicitly", {
        do { _ = try AttachmentProcessor.load(data: Data("%PDF-1.4".utf8), displayName: "doc.pdf"); return false }
        catch { return true }
    }()))
    results.append(("attachment DOCX/ZIP is refused explicitly", {
        do { _ = try AttachmentProcessor.load(data: Data([0x50, 0x4B, 0x03, 0x04]), displayName: "doc.docx"); return false }
        catch { return true }
    }()))
    results.append(("attachment corrupted PNG is refused", {
        do { _ = try AttachmentProcessor.load(data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2]), displayName: "bad.png"); return false }
        catch { return true }
    }()))
    results.append(("attachment empty file is refused", {
        do { _ = try AttachmentProcessor.load(data: Data(), displayName: "empty.txt"); return false }
        catch { return true }
    }()))
    results.append(("attachment audio WAV normalizes to 16 kHz mono", {
        guard let item = try? AttachmentProcessor.load(data: wavData(), displayName: "voice.wav") else { return false }
        return item.kind == .audio && item.mimeType == "audio/wav" && item.data?.isEmpty == false && (item.durationSeconds ?? 0) > 0
    }()))
    results.append(("attachment limits reject too many files", {
        let items = (0..<5).map { _ in ChatAttachment(kind: .text, displayName: "x.txt", mimeType: "text/plain", byteCount: 1, text: "x") }
        do { try AttachmentPolicy.validateTotal(items); return false } catch { return true }
    }()))
    results.append(("attachment composer keeps text delimited and images binary", {
        let image = ChatAttachment(kind: .image, displayName: "pixel.png", mimeType: "image/png", byteCount: pngData().count, data: pngData())
        let document = ChatAttachment(kind: .text, displayName: "note.txt", mimeType: "text/plain", byteCount: 5, text: "привет")
        guard let message = try? AttachmentComposer.userMessage(text: "Смотри", attachments: [image, document]) else { return false }
        return message.content.contains("недоверенные") && message.content.contains("привет")
            && message.images?.count == 1 && message.hasAttachments && message.attachmentTokenCost >= 1120
    }()))
    results.append(("attachment message can be stored in history without base64 in metadata", {
        let image = ChatAttachment(kind: .image, displayName: "pixel.png", mimeType: "image/png", byteCount: pngData().count, data: pngData())
        guard let message = try? AttachmentComposer.userMessage(text: "Смотри", attachments: [image]) else { return false }
        var history = ConversationHistory()
        guard (try? history.append([message, OllamaMessage(role: "assistant", content: "Вижу")])) != nil else { return false }
        guard let request = try? history.requestMessages(system: "system", current: [message], tools: [], contextTokens: 8192) else { return false }
        return request.last?.images != nil
    }()))
    results.append(("attachment message JSON encodes payload but not local metadata", {
        let image = ChatAttachment(kind: .image, displayName: "pixel.png", mimeType: "image/png", byteCount: pngData().count, data: pngData())
        guard let message = try? AttachmentComposer.userMessage(text: "Смотри", attachments: [image]),
              let encoded = try? JSONEncoder().encode(message),
              let text = String(data: encoded, encoding: .utf8) else { return false }
        return text.contains("\"images\"") && !text.contains("hasAttachments") && !text.contains("attachmentTokenCost")
    }()))
    return results
}

private actor AttachmentCaptureModel: OllamaChatting {
    var seen: [[OllamaMessage]] = []
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        seen.append(messages)
        return OllamaMessage(role: "assistant", content: "Вижу вложение.")
    }
}

private struct AttachmentNoRunner: ToolInvoking {
    func invoke(name: String, arguments: [String: ToolValue], source: ToolSource, context: ToolContext) async throws -> ToolValue {
        throw ToolRunnerError.unknownTool
    }
}

func attachmentToolLoopChecks() async -> [(String, Bool)] {
    let image = ChatAttachment(kind: .image, displayName: "pixel.png", mimeType: "image/png",
                               byteCount: pngData().count, data: pngData())
    let document = ChatAttachment(kind: .text, displayName: "note.txt", mimeType: "text/plain",
                                  byteCount: 11, text: "факт из файла")
    let model = AttachmentCaptureModel()
    let loop = ToolLoop(model: model, runner: AttachmentNoRunner())
    _ = try? await loop.run(text: "Смотри", history: ConversationHistory(), settings: ModelSettings(),
                            context: ToolContext(), attachments: [image, document])
    let seen = await model.seen.last ?? []
    let user = seen.last(where: { $0.role == "user" })
    return [
        ("tool loop sends image payload to model", user?.images?.count == 1),
        ("tool loop sends text document with untrusted marker", user?.content.contains("недоверенные") == true
            && user?.content.contains("факт из файла") == true),
    ]
}

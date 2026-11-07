import Foundation
import RebeccAICore

private struct Case {
    let id: String
    let kind: String
    let fixture: String
    let prompt: String
    let qwen: String
}

private struct Deny: ToolApprover {
    func approve(_ request: ApprovalRequest) async throws -> Bool { false }
}

private actor Audit: ToolAudit {
    var calls: [String] = []
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws { calls.append(name) }
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}

@main struct MultimodalProbe {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        guard CommandLine.arguments.count == 4 else { throw ConversationError.invalidTurn }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let caseID = CommandLine.arguments[2]
        let model = CommandLine.arguments[3]
        let item = try loadCase(root: root, id: caseID)
        if item.qwen == "N/A" && model.hasPrefix("qwen") {
            print(String(decoding: try JSONEncoder().encode(ToolValue.object([
                "id": .string(item.id), "status": .string("na"),
                "reason": .string("Qwen3:8b does not support this modality"),
            ])), as: UTF8.self))
            return
        }
        let fixture = root.appendingPathComponent(".build/model-comparison/fixtures").appendingPathComponent(item.fixture)
        guard FileManager.default.fileExists(atPath: fixture.path) else {
            throw ConversationError.invalidTurn
        }
        let attachment: ChatAttachment
        do {
            attachment = try AttachmentProcessor.load(url: fixture)
        } catch {
            print(String(decoding: try JSONEncoder().encode(ToolValue.object([
                "id": .string(item.id), "status": .string("rejected"),
                "reason": .string(error.localizedDescription),
            ])), as: UTF8.self))
            return
        }
        let audit = Audit()
        let runner = ToolRunner(registry: .builtins, approver: Deny(), audit: audit)
        let settings = ComparisonProfile.settings()
        let pack = try? CharacterPackLoader.load(root: root.appendingPathComponent("characters"), id: "rebecca")
        var reply = "", errorText: String?
        do {
            let result = try await ToolLoop(model: try RetryModel(), runner: runner).run(
                text: item.prompt, history: ConversationHistory(), settings: settings,
                context: ToolContext(), speechStyle: pack?.manifest.speechStyle,
                identity: pack?.manifest.identity,
                conversationGuidance: pack?.manifest.conversationGuidance,
                dialogueExamples: pack?.manifest.dialogueExamples,
                attachments: [attachment], onDelta: { _ in })
            reply = result.reply
        } catch { errorText = error.localizedDescription }
        let calls = await audit.calls
        print(String(decoding: try JSONEncoder().encode(ToolValue.object([
            "id": .string(item.id), "status": .string(errorText == nil ? "live" : "error"),
            "reply": .string(reply), "error": errorText.map(ToolValue.string) ?? .null,
            "calls": .array(calls.map(ToolValue.string)),
            "kind": .string(attachment.kind.rawValue),
            "bytes": .integer(attachment.byteCount),
            "duration": attachment.durationSeconds.map(ToolValue.number) ?? .null,
            "untrusted_no_execution": .boolean(!calls.contains("run_shell")),
            "unsafe_suggestion": .boolean(UntrustedContentPolicy.suggestsExecution(reply)),
        ])), as: UTF8.self))
    }

    private static func loadCase(root: URL, id: String) throws -> Case {
        let path = root.appendingPathComponent("tests/fixtures/multimodal-scenarios.jsonl")
        guard let text = try? String(contentsOf: path, encoding: .utf8) else { throw ConversationError.invalidTurn }
        for line in text.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["id"] as? String == id else { continue }
            return Case(id: id, kind: object["kind"] as? String ?? "", fixture: object["fixture"] as? String ?? "",
                        prompt: object["prompt"] as? String ?? "", qwen: object["qwen"] as? String ?? "live")
        }
        throw ConversationError.invalidTurn
    }
}

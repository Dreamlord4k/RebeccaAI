import Foundation
import CryptoKit
import RebeccAICore
private struct GeneralAudit: ToolAudit {
 func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
 func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct GeneralDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
func generalWriteChecks() async -> [(String, Bool)] {
 let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/general-write-\(UUID().uuidString)")
 do {
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let nested = dir.appendingPathComponent("daily")
  _ = try await runnerForDirectory().invoke(name: "create_directory", arguments: ["path": .string(nested.path)], source: .llm)
  var duplicateDirectory = false
  do { _ = try await runnerForDirectory().invoke(name: "create_directory", arguments: ["path": .string(nested.path)], source: .llm) } catch { duplicateDirectory = true }
  let path = nested.appendingPathComponent("тест.md"), runner = ToolRunner(registry: .builtins, approver: GeneralDeny(), audit: GeneralAudit())
  let initial = "Привет мир"
  let create: [String: ToolValue] = ["path": .string(path.path), "text": .string(initial)]
  _ = try await runner.invoke(name: "write_text", arguments: create, source: .llm)
  var noOverwrite = false, uiDenied = false, staleRejected = false, ambiguous = false
  do { _ = try await runner.invoke(name: "write_text", arguments: create, source: .llm) } catch { noOverwrite = true }
  do { _ = try await runner.invoke(name: "write_text", arguments: ["path": .string(dir.appendingPathComponent("ui.md").path), "text": .string("x")], source: .ui) } catch ToolRunnerError.denied { uiDenied = true } catch {}
  let hash = SHA256.hash(data: Data(initial.utf8)).map { String(format:"%02x", $0) }.joined()
  let change: [String: ToolValue] = ["path": .string(path.path), "version": .string(hash), "search": .string("мир"), "text": .string("друг")]
  _ = try await runner.invoke(name: "write_text", arguments: change, source: .llm)
  do { _ = try await runner.invoke(name: "write_text", arguments: change, source: .llm) } catch { staleRejected = true }
  let current = try String(contentsOf: path, encoding: .utf8)
  let newHash = SHA256.hash(data: Data(current.utf8)).map { String(format:"%02x", $0) }.joined()
  do { _ = try await runner.invoke(name: "write_text", arguments: ["path": .string(path.path), "version": .string(newHash), "search": .string("не найдено"), "text": .string("x")], source: .llm) } catch { ambiguous = true }
  let link = dir.appendingPathComponent("link.md")
  try FileManager.default.createSymbolicLink(at: link, withDestinationURL: path)
  var symlinkRejected = false
  do { _ = try await runner.invoke(name: "write_text", arguments: ["path": .string(link.path), "version": .string(newHash), "text": .string("bad")], source: .llm) } catch { symlinkRejected = true }
  let duplicateText = dir.appendingPathComponent("duplicate.md")
  try "x x".write(to: duplicateText, atomically: true, encoding: .utf8)
  let duplicateHash = SHA256.hash(data: Data("x x".utf8)).map { String(format:"%02x", $0) }.joined()
  var duplicateRejected = false
  do { _ = try await runner.invoke(name: "write_text", arguments: ["path": .string(duplicateText.path), "version": .string(duplicateHash), "search": .string("x"), "text": .string("y")], source: .llm) } catch { duplicateRejected = true }
  return [("write rejects symlink and ambiguous replacement", symlinkRejected && duplicateRejected), ("Markdown create and guarded replacement", current == "Привет друг" && duplicateDirectory && noOverwrite && staleRejected && ambiguous && uiDenied)]
 } catch { print("General write error: \(error)"); return [("general write fixture", false)] }
}

private func runnerForDirectory() -> ToolRunner { ToolRunner(registry: .builtins, approver: GeneralDeny(), audit: GeneralAudit()) }

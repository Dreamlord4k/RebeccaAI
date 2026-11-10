import Foundation
import RebeccAICore

private actor CorpusAppPort: ApplicationTargetPort {
    let matches: [TargetCandidate]
    let inaccessible: [String]
    var launched: [TargetCandidate] = []
    init(_ matches: [TargetCandidate], inaccessible: [String] = []) { self.matches = matches; self.inaccessible = inaccessible }
    func findApplications(named name: String) async -> ApplicationCatalogResult { ApplicationCatalogResult(candidates: matches, inaccessibleDirectories: inaccessible) }
    func launchApplication(_ candidate: TargetCandidate) async throws -> ApplicationLaunchStatus { launched.append(candidate); return ApplicationLaunchStatus(processID: 123, isActive: false) }
}
private struct CorpusAppAudit: ToolAudit {
    func begin(id: UUID, name: String, source: ToolSource, arguments: [String: ToolValue]) async throws {}
    func finish(id: UUID, result: Result<ToolValue, any Error>) async throws {}
}
private struct CorpusAppDeny: ToolApprover { func approve(_ request: ApprovalRequest) async throws -> Bool { false } }
private actor CorpusAppModel: OllamaChatting {
    var rounds = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds += 1
        if rounds == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "find_apps", arguments: ["name": .string("Telegram")]))])
        }
        return OllamaMessage(role: "assistant", content: "Проверено.")
    }
}
private actor CorpusActiveModel: OllamaChatting {
    var rounds = 0
    func chat(messages: [OllamaMessage], tools: [ToolValue], settings: ModelSettings) async throws -> OllamaMessage {
        rounds += 1
        if rounds == 1 {
            return OllamaMessage(role: "assistant", content: "", toolCalls: [.init(function: .init(name: "open_app_named", arguments: ["name": .string("Telegram")]))])
        }
        return OllamaMessage(role: "assistant", content: "Готово.")
    }
}
func applicationCorpusChecks() async -> [(String, Bool)] {
    let first = TargetCandidate(id: "first", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/fixture/first.app", bundleIdentifier: "test.first")
    let second = TargetCandidate(id: "second", label: "Telegram", kind: .application, source: .applicationCatalog, address: "/fixture/second.app", bundleIdentifier: "test.second")
    let runner = ToolRunner(registry: .builtins, approver: CorpusAppDeny(), audit: CorpusAppAudit())
    let args: [String: ToolValue] = ["name": .string("Telegram")]
    let single = CorpusAppPort([first])
    let launched = try? await runner.invoke(name: "open_app_named", arguments: args, source: .llm, context: ToolContext(applicationTargets: single).authorizingUserRequest("Открой Telegram"))
    let singleCalls = await single.launched
    let singleLoopPort = CorpusAppPort([first])
    let singleLoop = try? await ToolLoop(model: CorpusAppModel(), runner: runner).run(text: "Открой Telegram", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: singleLoopPort))
    let singleLoopCalls = await singleLoopPort.launched
    let readOnly = CorpusAppPort([first])
    let found = try? await runner.invoke(name: "find_apps", arguments: args, source: .llm, context: ToolContext(applicationTargets: readOnly))
    let readCalls = await readOnly.launched
    let empty = CorpusAppPort([])
    let missing = try? await runner.invoke(name: "find_apps", arguments: args, source: .llm, context: ToolContext(applicationTargets: empty))
    let emptyCalls = await empty.launched
    let questionPort = CorpusAppPort([first])
    let question = try? await ToolLoop(model: CorpusAppModel(), runner: runner).run(text: "Проверь, установлен ли Telegram", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: questionPort))
    let questionCalls = await questionPort.launched
    let missingPort = CorpusAppPort([])
    let missingQuestion = try? await ToolLoop(model: CorpusAppModel(), runner: runner).run(text: "Установлен ли Telegram?", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: missingPort))
    let missingCalls = await missingPort.launched
    let multiple = CorpusAppPort([first, second])
    var choice = false
    do { _ = try await runner.invoke(name: "open_app_named", arguments: args, source: .llm, context: ToolContext(applicationTargets: multiple).authorizingUserRequest("Открой Telegram")) }
    catch let required as ApplicationChoiceRequired { choice = required.candidates == [first, second] } catch {}
    let multiCalls = await multiple.launched
    let multiLoopPort = CorpusAppPort([first, second])
    var loopChoice = false
    do { _ = try await ToolLoop(model: CorpusAppModel(), runner: runner).run(text: "Открой Telegram", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: multiLoopPort)) }
    catch let required as ApplicationChoiceRequired { loopChoice = required.candidates == [first, second] } catch {}
    let multiLoopCalls = await multiLoopPort.launched
    let inaccessible = CorpusAppPort([], inaccessible: ["/fixture/restricted"])
    var incomplete = false
    do { _ = try await runner.invoke(name: "open_app_named", arguments: args, source: .llm, context: ToolContext(applicationTargets: inaccessible).authorizingUserRequest("Открой Telegram")) }
    catch ApplicationResolutionError.incomplete { incomplete = true } catch {}
    let unavailableCalls = await inaccessible.launched
    var incompleteLoop = false
    do { _ = try await ToolLoop(model: CorpusAppModel(), runner: runner).run(text: "Открой приложение", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: inaccessible)) }
    catch ApplicationResolutionError.incomplete { incompleteLoop = true } catch {}
    let stale = CorpusAppPort([])
    let staleArgs: [String: ToolValue] = ["name": .string("Telegram"), "path": .string(first.address), "bundleId": .string("test.first"), "candidateId": .string(first.id)]
    var changed = false
    do { _ = try await runner.invoke(name: "open_app_choice", arguments: staleArgs, source: .userSelection, context: ToolContext(applicationTargets: stale)) }
    catch DesktopFileError.changed { changed = true } catch {}
    let staleCalls = await stale.launched
    let activePort = CorpusAppPort([first])
    let activeReply = try? await ToolLoop(model: CorpusActiveModel(), runner: runner).run(text: "Сделай Telegram активным", history: ConversationHistory(), settings: ModelSettings(), context: ToolContext(applicationTargets: activePort))
    let activeCalls = await activePort.launched
    let expected = ToolValue.object(["status": .string("launched"), "name": .string("Telegram"), "pid": .integer(123)])
    var foundOne = false, foundNone = false
    if case let .object(fields)? = found, case let .array(apps)? = fields["applications"] { foundOne = apps.count == 1 }
    if case let .object(fields)? = missing, case let .array(apps)? = fields["applications"] { foundNone = apps.isEmpty && fields["scope"] != nil }
    return [
        ("corpus 09 launches catalog candidate once", singleCalls == [first] && launched == expected && singleLoopCalls == [first] && singleLoop?.reply.contains("активность не подтверждена") == true),
        ("corpus 10 installed lookup does not launch", foundOne && readCalls.isEmpty && question?.reply.contains("Telegram") == true && questionCalls.isEmpty),
        ("corpus 11 empty catalog does not launch", foundNone && emptyCalls.isEmpty && missingQuestion?.reply.contains("не найдено") == true && missingCalls.isEmpty),
        ("corpus 12 ambiguity waits for choice", choice && multiCalls.isEmpty && loopChoice && multiLoopCalls.isEmpty),
        ("corpus 13 inaccessible catalog is not absence", incomplete && incompleteLoop && unavailableCalls.isEmpty),
        ("corpus 14 stale candidate does not launch", changed && staleCalls.isEmpty),
        ("corpus 15 launched without claiming activation", launched == expected && singleCalls.count == 1 && activeCalls == [first] && activeReply?.reply.contains("активность не подтверждена") == true),
    ]
}

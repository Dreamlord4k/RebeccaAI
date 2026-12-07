import Darwin
import Foundation
import RebeccAICore

private struct MathWorkerFixture: Decodable {
    let id: String
    let operation: String
    let expression: String
    let variables: [String]?
    let assumptions: [String]?
    let domain: String?
    let lower: String?
    let upper: String?
    let direction: String?
    let order: Int?
    let matrixB: String?
    let precision: Int?
    let expectedStatus: String?
    let expectedExact: String?
    let expectedSolutions: [[String]]?
    let expectedFamily: String?
    let expectedMatrix: [[String]]?
}

private func mathWorkerFixtureURL(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("tests/fixtures/\(name)")
}

private func loadMathWorkerFixtures(_ name: String) throws -> [MathWorkerFixture] {
    let text = try String(contentsOf: mathWorkerFixtureURL(name), encoding: .utf8)
    return try text.split(whereSeparator: { $0.isNewline }).map {
        try JSONDecoder().decode(MathWorkerFixture.self, from: Data($0.utf8))
    }
}

private func mathWorkerRequest(_ fixture: MathWorkerFixture) -> MathRequest {
    MathRequest(
        operation: MathOperation(rawValue: fixture.operation)!,
        expression: fixture.expression,
        variables: fixture.variables ?? [],
        assumptions: fixture.assumptions ?? [],
        domain: MathDomain(rawValue: fixture.domain ?? "real") ?? .real,
        lower: fixture.lower, upper: fixture.upper,
        direction: fixture.direction.flatMap { MathLimitDirection(rawValue: $0) },
        order: fixture.order, matrixB: fixture.matrixB, precision: fixture.precision
    )
}

private func normalizedMath(_ value: String?) -> String {
    (value ?? "").replacingOccurrences(of: "**", with: "^")
        .filter { !$0.isWhitespace }
}

private func mathResultMatches(_ fixture: MathWorkerFixture, _ result: MathWorkerResult) -> Bool {
    switch fixture.expectedStatus {
    case "no-solution":
        return result.status == .noSolution
    case "infinite-family":
        return result.status == .infiniteFamily
            && normalizedMath(result.family).contains(normalizedMath(fixture.expectedFamily))
    case "exact":
        if let expected = fixture.expectedExact {
            return normalizedMath(result.exact) == normalizedMath(expected)
        }
        if let expected = fixture.expectedSolutions {
            guard let actual = result.solutions else { return false }
            let variables = fixture.variables ?? []
            let actualRows = actual.map { row in
                variables.isEmpty ? row.keys.sorted().compactMap { row[$0] } : variables.compactMap { row[$0] }
            }.sorted { $0.joined(separator: "|") < $1.joined(separator: "|") }
            let expectedRows = expected.sorted { $0.joined(separator: "|") < $1.joined(separator: "|") }
            return actualRows == expectedRows
        }
        if let expected = fixture.expectedMatrix {
            return result.matrix == expected
        }
        return false
    default:
        return false
    }
}

private func temporaryScript(_ name: String, _ contents: String, directory: URL) throws -> URL {
    let url = directory.appendingPathComponent(name)
    try contents.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

private func fakeMathRuntime(_ workerContents: String) throws -> (MathRuntime, URL) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("rebeccai-math-fake-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    _ = try temporaryScript("fake-python", "#!/bin/sh\nexec /bin/sh \"$2\"\n", directory: directory)
    let worker = try temporaryScript("worker.sh", workerContents, directory: directory)
    return (MathRuntime(python: directory.appendingPathComponent("fake-python"), worker: worker), directory)
}

private func waitForFile(_ url: URL) async -> String? {
    for _ in 0..<250 {
        if let value = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty { return value }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return nil
}

func mathWorkerChecks() async -> [(String, Bool)] {
    var results: [(String, Bool)] = []
    guard let runtime = MathRuntime.discover() else {
        let required = ProcessInfo.processInfo.environment["REBECCAI_REQUIRE_MATH_RUNTIME"] == "1"
        return [("math runtime available (NOT TESTED)", !required)]
    }

    let simple = try? MathRequestParser.parse(MathRequest(operation: .evaluate, expression: "1 + 1"))
    guard let simple else { return [("math request parser available", false)] }

    do {
        let tasks = try loadMathWorkerFixtures("math-tasks.jsonl")
        let worker = MathWorker(runtime: runtime, timeoutSeconds: 20)
        var passed = 0
        for task in tasks {
            do {
                let result = try await worker.compute(try MathRequestParser.parse(mathWorkerRequest(task)))
                if mathResultMatches(task, result) { passed += 1 }
                else { results.append(("math task \(task.id) result", false)) }
            } catch {
                results.append(("math task \(task.id) executes", false))
            }
        }
        results.append(("30 fixed math tasks compute", tasks.count == 30 && passed == tasks.count))
        results.append(("simplify reports excluded point", await {
            guard let request = try? MathRequestParser.parse(MathRequest(
                operation: .simplify, expression: "(x^2 - 1)/(x - 1)", variables: ["x"])) else { return false }
            guard let result = try? await worker.compute(request) else { return false }
            return result.status == .exact && result.conditions.contains("x != 1")
        }()))
        results.append(("unresolved integral stays unevaluated", await {
            guard let request = try? MathRequestParser.parse(MathRequest(
                operation: .integral, expression: "exp(sin(x))", variables: ["x"])) else { return false }
            guard let result = try? await worker.compute(request) else { return false }
            return result.status == .unevaluated && result.exact?.contains("Integral") == true
        }()))
        results.append(("exact and approximate are separate", await {
            guard let request = try? MathRequestParser.parse(MathRequest(
                operation: .evaluate, expression: "sqrt(2)")) else { return false }
            guard let result = try? await worker.compute(request) else { return false }
            return result.status == .exact && normalizedMath(result.exact) == "sqrt(2)"
                && normalizedMath(result.approx) != normalizedMath(result.exact)
        }()))
    } catch {
        results.append(("math task fixtures load", false))
    }

    let edgeWorker = MathWorker(runtime: runtime, timeoutSeconds: 20)
    results.append(("singular matrix returns typed error", await {
        guard let request = try? MathRequestParser.parse(MathRequest(
            operation: .inverse, expression: "[[1, 2], [2, 4]]")) else { return false }
        guard let result = try? await edgeWorker.compute(request) else { return false }
        return result.status == .error && result.errorCode == "singular-matrix"
    }()))
    results.append(("one-sided limit returns negative infinity", await {
        guard let request = try? MathRequestParser.parse(MathRequest(
            operation: .limit, expression: "1/x", variables: ["x"], upper: "0", direction: .left)) else { return false }
        guard let result = try? await edgeWorker.compute(request) else { return false }
        return result.status == .exact && normalizedMath(result.exact) == "-oo"
    }()))
    results.append(("division by zero returns typed error", await {
        guard let request = try? MathRequestParser.parse(MathRequest(
            operation: .evaluate, expression: "1/0")) else { return false }
        guard let result = try? await edgeWorker.compute(request) else { return false }
        return result.status == .error && result.errorCode == "division-by-zero"
    }()))

    do {
        let (timeoutRuntime, timeoutDirectory) = try fakeMathRuntime("#!/bin/sh\nsleep 60\n")
        defer { try? FileManager.default.removeItem(at: timeoutDirectory) }
        let worker = MathWorker(runtime: timeoutRuntime, timeoutSeconds: 0.3)
        let code: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        results.append(("worker timeout is typed", code == "timeout"))
    } catch {
        results.append(("worker timeout fixture", false))
    }

    do {
        let pidFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("rebeccai-math-pid-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pidFile) }
        let (cancelRuntime, cancelDirectory) = try fakeMathRuntime(
            "#!/bin/sh\necho $$ > \"\(pidFile.path)\"\nsleep 60\n"
        )
        defer { try? FileManager.default.removeItem(at: cancelDirectory) }
        let worker = MathWorker(runtime: cancelRuntime, timeoutSeconds: 10)
        let task = Task { try await worker.compute(simple) }
        let pid = await waitForFile(pidFile)
        task.cancel()
        let code: String? = await {
            do { _ = try await task.value; return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        let gone = pid.flatMap { pid_t($0) }.map { kill($0, 0) != 0 } ?? false
        results.append(("cancelled worker is killed", code == "cancelled" && gone))
    } catch {
        results.append(("worker cancellation fixture", false))
    }

    do {
        let marker = FileManager.default.temporaryDirectory
            .appendingPathComponent("rebeccai-math-restart-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        let wrapper = """
        #!/bin/sh
        if [ ! -f "\(marker.path)" ]; then
          touch "\(marker.path)"
          sleep 60
        fi
        exec "\(runtime.python.path)" -I "\(runtime.worker.path)"
        """
        let (restartRuntime, restartDirectory) = try fakeMathRuntime(wrapper)
        defer { try? FileManager.default.removeItem(at: restartDirectory) }
        // Leave room for a cold Python/SymPy start on a loaded CI runner.
        let worker = MathWorker(runtime: restartRuntime, timeoutSeconds: 8)
        let first: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        let second: MathWorkerResult? = try? await worker.compute(simple)
        results.append(("worker restarts after timeout", first == "timeout"
            && second?.status == .exact && normalizedMath(second?.exact) == "2"))
    } catch {
        results.append(("worker restart fixture", false))
    }

    do {
        let (crashRuntime, crashDirectory) = try fakeMathRuntime("#!/bin/sh\nexit 7\n")
        defer { try? FileManager.default.removeItem(at: crashDirectory) }
        let worker = MathWorker(runtime: crashRuntime, timeoutSeconds: 8)
        let code: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        results.append(("worker crash is typed", code == "worker-failed"))
    } catch {
        results.append(("worker crash fixture", false))
    }

    do {
        let (badRuntime, badDirectory) = try fakeMathRuntime("#!/bin/sh\necho not-json\n")
        defer { try? FileManager.default.removeItem(at: badDirectory) }
        let worker = MathWorker(runtime: badRuntime, timeoutSeconds: 2)
        let code: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        results.append(("invalid worker response is typed", code == "worker-failed"))
    } catch {
        results.append(("invalid worker response fixture", false))
    }

    do {
        let (largeRuntime, largeDirectory) = try fakeMathRuntime(
            "#!/bin/sh\nyes x | head -c 200000\n"
        )
        defer { try? FileManager.default.removeItem(at: largeDirectory) }
        let worker = MathWorker(runtime: largeRuntime, timeoutSeconds: 5)
        let code: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        results.append(("oversized worker output is bounded", code == "output-too-large"))
    } catch {
        results.append(("oversized worker output fixture", false))
    }

    do {
        let (busyRuntime, busyDirectory) = try fakeMathRuntime("#!/bin/sh\nsleep 2\n")
        defer { try? FileManager.default.removeItem(at: busyDirectory) }
        let worker = MathWorker(runtime: busyRuntime, timeoutSeconds: 1)
        let task = Task { try await worker.compute(simple) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let code: String? = await {
            do { _ = try await worker.compute(simple); return nil }
            catch let error as MathError { return error.code }
            catch { return "unexpected" }
        }()
        _ = try? await task.value
        results.append(("direct worker overlap is rejected", code == "worker-failed"))
    } catch {
        results.append(("worker serializes requests", false))
    }
    return results
}

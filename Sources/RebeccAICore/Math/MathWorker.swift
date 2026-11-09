import Darwin
import Foundation

public struct MathRuntime: Sendable, Equatable {
    public let python: URL
    public let worker: URL

    public init(python: URL, worker: URL) {
        self.python = python; self.worker = worker
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: python.path)
            && FileManager.default.fileExists(atPath: worker.path)
    }

    public static func discover(environment: [String: String] = ProcessInfo.processInfo.environment,
                                bundle: Bundle = .main,
                                currentDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) -> MathRuntime? {
        if let root = environment["REBECCAI_MATH_RUNTIME"], !root.isEmpty {
            let runtime = URL(fileURLWithPath: root, isDirectory: true)
            let worker = environment["REBECCAI_MATH_WORKER"].map { URL(fileURLWithPath: $0) }
                ?? currentDirectory.appendingPathComponent("resources/math/math_worker.py")
            let value = MathRuntime(python: runtime.appendingPathComponent("python/bin/python3"),
                                    worker: worker)
            return value.isAvailable ? value : nil
        }
        if let resources = bundle.resourceURL {
            let value = MathRuntime(python: resources.appendingPathComponent("math-runtime/python/bin/python3"),
                                    worker: resources.appendingPathComponent("math/math_worker.py"))
            if value.isAvailable { return value }
        }
        let value = MathRuntime(python: currentDirectory.appendingPathComponent(".build/math-runtime/python/bin/python3"),
                                worker: currentDirectory.appendingPathComponent("resources/math/math_worker.py"))
        return value.isAvailable ? value : nil
    }
}

public actor MathWorker: MathComputing {
    private let runtime: MathRuntime
    private let timeoutSeconds: Double
    private var busy = false

    public init(runtime: MathRuntime, timeoutSeconds: Double = 12) {
        self.runtime = runtime
        self.timeoutSeconds = max(0.2, timeoutSeconds)
    }

    public func compute(_ parsed: MathParsedRequest) async throws -> MathWorkerResult {
        guard !busy else { throw MathError.workerFailed("a math request is already running") }
        busy = true
        defer { busy = false }
        guard runtime.isAvailable else { throw MathError.unavailable }

        let requestData: Data
        do { requestData = try JSONEncoder().encode(MathWorkerRequest(parsed)) }
        catch { throw MathError.workerFailed("cannot encode request") }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rebeccai-math-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { throw MathError.workerFailed("cannot create worker directory") }
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("request.json")
        let output = directory.appendingPathComponent("response.json")
        let errors = directory.appendingPathComponent("stderr.log")
        do {
            try (requestData + Data([10])).write(to: input, options: .atomic)
            FileManager.default.createFile(atPath: output.path, contents: nil)
            FileManager.default.createFile(atPath: errors.path, contents: nil)
        } catch {
            throw MathError.workerFailed("cannot prepare worker files")
        }

        let pid = try spawn(input: input, output: output, errors: errors, directory: directory)
        let status = try await wait(pid: pid)
        let stdout = try readBounded(output, limit: 128 * 1024)
        let stderr = (try? readBounded(errors, limit: 4096)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard !stdout.isEmpty else {
            let termination = status & 0x7f
            if termination == SIGXCPU || termination == SIGKILL { throw MathError.timeout }
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MathError.workerFailed(detail.isEmpty ? "worker exited with status \(status)" : detail)
        }
        let result: MathWorkerResult
        do { result = try JSONDecoder().decode(MathWorkerResult.self, from: stdout) }
        catch { throw MathError.workerFailed("invalid worker response") }
        guard result.requestID == parsed.request.requestID.uuidString else {
            throw MathError.workerFailed("worker response requestID mismatch")
        }
        return result
    }

    private func spawn(input: URL, output: URL, errors: URL, directory: URL) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        let inputPath = strdup(input.path), outputPath = strdup(output.path), errorsPath = strdup(errors.path)
        defer { free(inputPath); free(outputPath); free(errorsPath) }
        guard posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, inputPath, O_RDONLY, 0) == 0,
              posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, outputPath,
                                               O_WRONLY | O_CREAT | O_TRUNC, 0o600) == 0,
              posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, errorsPath,
                                               O_WRONLY | O_CREAT | O_TRUNC, 0o600) == 0 else {
            posix_spawn_file_actions_destroy(&actions)
            throw MathError.workerFailed("cannot configure worker pipes")
        }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attributes, 0)

        let script = "ulimit -t 11 -f 1024; exec \"$0\" -I \"$1\""
        let arguments = ["/bin/sh", "-c", script, runtime.python.path, runtime.worker.path]
        var argumentPointers = arguments.map { strdup($0) }
        argumentPointers.append(nil)
        let environment = [
            "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME=\(directory.path)",
            "TMPDIR=\(directory.path)",
            "PYTHONHASHSEED=0",
            "PYTHONDONTWRITEBYTECODE=1",
            "LC_ALL=C",
        ]
        var environmentPointers = environment.map { strdup($0) }
        environmentPointers.append(nil)

        var pid: pid_t = 0
        let result = argumentPointers.withUnsafeMutableBufferPointer { argumentBuffer in
            environmentPointers.withUnsafeMutableBufferPointer { environmentBuffer in
                posix_spawn(&pid, "/bin/sh", &actions, &attributes,
                            argumentBuffer.baseAddress, environmentBuffer.baseAddress)
            }
        }
        for pointer in argumentPointers where pointer != nil { free(pointer) }
        for pointer in environmentPointers where pointer != nil { free(pointer) }
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attributes)
        guard result == 0 else { throw MathError.workerFailed("cannot start math worker (\(result))") }
        return pid
    }

    private func wait(pid: pid_t) async throws -> Int32 {
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(timeoutSeconds * 1_000_000_000)
        while true {
            var status: Int32 = 0
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid { return status }
            if result < 0 {
                if errno == EINTR { continue }
                throw MathError.workerFailed("waitpid failed")
            }
            if Task.isCancelled {
                terminate(pid)
                throw MathError.cancelled
            }
            if DispatchTime.now().uptimeNanoseconds >= deadline {
                terminate(pid)
                throw MathError.timeout
            }
            do { try await Task.sleep(nanoseconds: 5_000_000) }
            catch {
                terminate(pid)
                throw MathError.cancelled
            }
        }
    }

    private func terminate(_ pid: pid_t) {
        _ = kill(-pid, SIGKILL)
        _ = kill(pid, SIGKILL)
        var status: Int32 = 0
        _ = waitpid(pid, &status, 0)
    }

    private func readBounded(_ url: URL, limit: Int) throws -> Data {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= limit else { throw MathError.outputTooLarge }
        let data = try Data(contentsOf: url)
        guard data.count <= limit else { throw MathError.outputTooLarge }
        return data
    }
}

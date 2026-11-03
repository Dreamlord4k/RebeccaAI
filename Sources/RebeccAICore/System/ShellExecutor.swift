import Darwin
import Foundation

public struct ShellExecutor: ShellPort {
    private let timeoutSeconds: Int
    public init(timeoutSeconds: Int = AgentLimits.defaultTimeoutSeconds) { self.timeoutSeconds = timeoutSeconds }
    public func run(command: String) async throws -> ShellResult {
        try await execute(executable: "/bin/zsh", arguments: ["-f", "-c", command])
    }
    public func runReadOnly(_ command: ReadOnlyCommand) async throws -> ShellResult {
        try await execute(executable: command.executable, arguments: command.arguments)
    }
    private func execute(executable: String, arguments: [String]) async throws -> ShellResult {
        guard AgentLimits.timeoutRange.contains(timeoutSeconds) else { throw ShellError.invalidTimeout }
        let job = ShellJob(executable: executable, arguments: arguments, timeoutSeconds: timeoutSeconds)
        return try await withTaskCancellationHandler {
            let result = try await Task.detached { try job.execute() }.value
            try Task.checkCancellation()
            return result
        } onCancel: { job.cancel() }
    }
}

private final class ShellJob: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private let executable: String
    private let arguments: [String]
    private let timeoutSeconds: TimeInterval
    init(executable: String, arguments: [String], timeoutSeconds: Int) { self.executable = executable; self.arguments = arguments; self.timeoutSeconds = TimeInterval(timeoutSeconds) }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    private func isCancelled() -> Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    func execute() throws -> ShellResult {
        guard !isCancelled() else { throw CancellationError() }
        var out: [Int32] = [0, 0], err: [Int32] = [0, 0]
        guard pipe(&out) == 0 else { throw ShellError.spawn(errno) }
        guard pipe(&err) == 0 else { close(out[0]); close(out[1]); throw ShellError.spawn(errno) }
        defer { close(out[0]); close(err[0]) }
        var actions: posix_spawn_file_actions_t?
        var attrs: posix_spawnattr_t?
        let initActions = posix_spawn_file_actions_init(&actions)
        guard initActions == 0 else { close(out[1]); close(err[1]); throw ShellError.spawn(initActions) }
        let initAttrs = posix_spawnattr_init(&attrs)
        guard initAttrs == 0 else {
            posix_spawn_file_actions_destroy(&actions); close(out[1]); close(err[1]); throw ShellError.spawn(initAttrs)
        }
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attrs) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let setup = [
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0),
            posix_spawn_file_actions_adddup2(&actions, out[1], STDOUT_FILENO),
            posix_spawn_file_actions_adddup2(&actions, err[1], STDERR_FILENO),
            posix_spawn_file_actions_addclose(&actions, out[0]), posix_spawn_file_actions_addclose(&actions, err[0]),
            posix_spawn_file_actions_addclose(&actions, out[1]), posix_spawn_file_actions_addclose(&actions, err[1]),
            posix_spawn_file_actions_addchdir_np(&actions, home),
            posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_SETPGROUP)), posix_spawnattr_setpgroup(&attrs, 0),
        ]
        if let error = setup.first(where: { $0 != 0 }) { close(out[1]); close(err[1]); throw ShellError.spawn(error) }
        let args = [executable] + arguments
        let user = ProcessInfo.processInfo.environment["USER"] ?? NSUserName()
        let environment = [
            "PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME=\(home)", "TMPDIR=\(NSTemporaryDirectory())", "USER=\(user)", "SHELL=/bin/zsh",
            "LANG=C.UTF-8", "LC_ALL=C.UTF-8",
        ]
        var argv = args.map { strdup($0) } + [nil]
        var envp = environment.map { strdup($0) } + [nil]
        defer { for item in argv + envp { free(item) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, executable, &actions, &attrs, &argv, &envp)
        close(out[1]); close(err[1])
        guard rc == 0 else { throw ShellError.spawn(rc) }
        _ = fcntl(out[0], F_SETFL, O_NONBLOCK); _ = fcntl(err[0], F_SETFL, O_NONBLOCK)
        var data = [Data(), Data()], openStreams = [true, true], total = 0, truncated = false
        let start = ProcessInfo.processInfo.systemUptime
        var stopping: TimeInterval? = nil
        var timedOut = false, reaped = false
        var status: Int32 = 0
        while true {
            if !openStreams.contains(true), waitpid(pid, &status, WNOHANG) == pid { reaped = true; break }
            let now = ProcessInfo.processInfo.systemUptime
            if stopping == nil && (isCancelled() || now - start >= timeoutSeconds) {
                timedOut = !isCancelled(); stopping = now; kill(-pid, SIGTERM); kill(pid, SIGTERM)
            }
            if let stopping, now - stopping >= 1 { kill(-pid, SIGKILL); kill(pid, SIGKILL); break }
            var descriptors = [pollfd(fd: openStreams[0] ? out[0] : -1, events: Int16(POLLIN | POLLHUP), revents: 0),
                               pollfd(fd: openStreams[1] ? err[0] : -1, events: Int16(POLLIN | POLLHUP), revents: 0)]
            _ = poll(&descriptors, 2, 50)
            for i in 0..<2 where openStreams[i] && descriptors[i].revents != 0 {
                var buffer = [UInt8](repeating: 0, count: 8192)
                let count = read(i == 0 ? out[0] : err[0], &buffer, buffer.count)
                if count > 0 {
                    let kept = max(0, min(count, 1_048_576 - total))
                    data[i].append(contentsOf: buffer.prefix(kept)); total += kept
                    if kept < count { truncated = true }
                } else if count == 0 || (errno != EAGAIN && errno != EINTR) { openStreams[i] = false }
            }
        }
        if !reaped { while waitpid(pid, &status, 0) < 0 && errno == EINTR {} }
        if isCancelled() { throw CancellationError() }
        if timedOut { throw ShellError.timeout }
        let exitCode = status & 0x7f == 0 ? Int((status >> 8) & 0xff) : 128 + Int(status & 0x7f)
        return ShellResult(stdout: String(decoding: data[0], as: UTF8.self), stderr: String(decoding: data[1], as: UTF8.self),
                           exitCode: exitCode, truncated: truncated)
    }
}

import Darwin
import Foundation

struct Outcome {
    let name: String
    let pid: pid_t
    let exitCode: Int32
    let signal: Int32
    let killed: Bool
    let elapsed: Double
    let stdout: String
    let stderr: String
}

func shellCommand(_ script: String) -> [String] {
    ["/bin/sh", "-c", script]
}

func spawn(name: String, script: String, timeout: Double) -> Outcome {
    var outPipe: [Int32] = [0, 0]
    var errPipe: [Int32] = [0, 0]
    guard pipe(&outPipe) == 0, pipe(&errPipe) == 0 else {
        fatalError("pipe failed")
    }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO)
    posix_spawn_file_actions_adddup2(&actions, errPipe[1], STDERR_FILENO)
    posix_spawn_file_actions_addclose(&actions, outPipe[0])
    posix_spawn_file_actions_addclose(&actions, outPipe[1])
    posix_spawn_file_actions_addclose(&actions, errPipe[0])
    posix_spawn_file_actions_addclose(&actions, errPipe[1])

    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
    posix_spawnattr_setpgroup(&attr, 0)

    var args = shellCommand(script).map { strdup($0) }
    args.append(nil)
    var pid: pid_t = 0
    let started = DispatchTime.now().uptimeNanoseconds
    let rc = posix_spawn(&pid, "/bin/sh", &actions, &attr, &args, environ)
    for arg in args where arg != nil { free(arg) }
    posix_spawn_file_actions_destroy(&actions)
    posix_spawnattr_destroy(&attr)
    guard rc == 0 else {
        fatalError("posix_spawn failed: \(rc)")
    }
    close(outPipe[1]); close(errPipe[1])

    var status: Int32 = 0
    var killed = false
    let deadline = started + UInt64(timeout * 1_000_000_000)
    while true {
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid { break }
        if DispatchTime.now().uptimeNanoseconds >= deadline {
            killed = true
            _ = kill(-pid, SIGKILL)
            _ = kill(pid, SIGKILL)
            _ = waitpid(pid, &status, 0)
            break
        }
        usleep(10_000)
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000

    func readAll(_ fd: Int32) -> String {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let stdout = readAll(outPipe[0])
    let stderr = readAll(errPipe[0])
    close(outPipe[0]); close(errPipe[0])

    let exitCode = (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
    let signal = (status & 0x7f) != 0 ? status & 0x7f : 0
    return Outcome(name: name, pid: pid, exitCode: exitCode, signal: signal, killed: killed,
                   elapsed: elapsed, stdout: stdout, stderr: stderr)
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let python = root.appendingPathComponent(".build/math-runtime/python/bin/python3").path
let burn = root.appendingPathComponent("spikes/math-worker/burn.py").path
let escapedPython = "'" + python.replacingOccurrences(of: "'", with: "'\\''") + "'"
let escapedBurn = "'" + burn.replacingOccurrences(of: "'", with: "'\\''") + "'"

func run(_ name: String, _ script: String, timeout: Double) -> Outcome {
    let outcome = spawn(name: name, script: script, timeout: timeout)
    print("[\(name)] exit=\(outcome.exitCode) signal=\(outcome.signal) killed=\(outcome.killed) elapsed=\(String(format: "%.2f", outcome.elapsed))s")
    if !outcome.stdout.isEmpty { print("  stdout: \(outcome.stdout)") }
    if !outcome.stderr.isEmpty { print("  stderr: \(outcome.stderr.prefix(300))") }
    return outcome
}

_ = run("cpu-ulimit", "ulimit -t 1; exec \(escapedPython) \(escapedBurn) cpu", timeout: 5)
_ = run("cpu-self-limit", "SPIKE_SELF_LIMIT=1 exec \(escapedPython) \(escapedBurn) cpu", timeout: 6)
_ = run("memory-ulimit-v", "ulimit -v 2097152 2>&1; exec \(escapedPython) \(escapedBurn) mem", timeout: 8)
_ = run("memory-self-limit", "SPIKE_SELF_LIMIT=1 exec \(escapedPython) \(escapedBurn) mem", timeout: 8)
_ = run("group-timeout", "exec \(escapedPython) \(escapedBurn) sleep", timeout: 1)
let sympy = run("sympy", "exec \(escapedPython) \(escapedBurn) sympy", timeout: 20)
if !sympy.stdout.contains("exact") { exit(1) }

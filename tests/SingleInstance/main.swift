import Darwin
import Foundation

let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--hold"), index + 1 < arguments.count {
    let file = URL(fileURLWithPath: arguments[index + 1])
    guard let lock = SingleInstanceLock(file: file) else { exit(2) }
    print("locked")
    fflush(stdout)
    sleep(3)
    withExtendedLifetime(lock) {}
    exit(0)
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent(".build/single-instance-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let file = root.appendingPathComponent("instance.lock")

let child = Process()
child.executableURL = URL(fileURLWithPath: arguments[0])
child.arguments = ["--hold", file.path]
let pipe = Pipe()
child.standardOutput = pipe
try child.run()
let announcement = pipe.fileHandleForReading.availableData
precondition(String(data: announcement, encoding: .utf8)?.contains("locked") == true)
precondition(SingleInstanceLock(file: file) == nil, "second instance acquired the lock")
child.terminate()
child.waitUntilExit()
let afterCrash = SingleInstanceLock(file: file)
precondition(afterCrash != nil, "lock was not released after process exit")
afterCrash?.release()
print("PASS: single instance lock rejects a concurrent process and recovers")

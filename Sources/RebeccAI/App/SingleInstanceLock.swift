import Darwin
import Foundation

/// Holds an exclusive advisory lock for the lifetime of the process. The kernel
/// releases it automatically if the process crashes or exits.
final class SingleInstanceLock {
    private let descriptor: Int32?
    private let file: URL

    init?(file: URL) {
        self.file = file
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let fd = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return nil }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
                close(fd)
                return nil
            }
            descriptor = fd
            _ = ftruncate(fd, 0)
            let pid = "\(getpid())\n"
            _ = pid.withCString { write(fd, $0, strlen($0)) }
        } catch {
            return nil
        }
    }

    func release() {
        guard let descriptor else { return }
        _ = flock(descriptor, LOCK_UN)
        close(descriptor)
    }

    deinit { release() }
}

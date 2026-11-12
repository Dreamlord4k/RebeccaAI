import CryptoKit
import Darwin
import Foundation

public enum WriteTextError: Error, LocalizedError, Sendable {
    case invalidPath, tooLarge, exists, unsupported, changed, appendRequiresVersion, appendWithSearch, appendTargetMissing, io(Int32)
    public var errorDescription: String? {
        switch self {
        case .invalidPath: "Укажите допустимый абсолютный путь к файлу в существующей папке."
        case .tooLarge: "Файл или новый текст превышает 64 КиБ."
        case .exists: "Файл уже существует; для перезаписи включите соответствующий параметр."
        case .unsupported: "Нельзя записывать через символьную ссылку или в специальный файл."
        case .changed: "Файл или его папка изменились; проверьте содержимое перед повтором."
        case .appendRequiresVersion: "Для добавления нужна версия файла, полученная из read_text."
        case .appendWithSearch: "Добавление несовместимо с заменой фрагмента."
        case .appendTargetMissing: "Файл для добавления не найден."
        case .io(let code): "Ошибка записи файла (код \(code))."
        }
    }
}

private struct FileFingerprint: Equatable, Sendable {
    let device: UInt64, inode: UInt64, size: Int64
    let modifiedSec: Int, modifiedNsec: Int, changedSec: Int, changedNsec: Int
    let mode: mode_t
    init(_ value: stat) {
        device = UInt64(value.st_dev); inode = UInt64(value.st_ino); size = value.st_size
        modifiedSec = value.st_mtimespec.tv_sec; modifiedNsec = value.st_mtimespec.tv_nsec
        changedSec = value.st_ctimespec.tv_sec; changedNsec = value.st_ctimespec.tv_nsec
        mode = value.st_mode
    }
}

public struct PreparedTextWrite: Sendable {
    private let parent: FileTarget
    private let name: String
    private let originalPath: String
    private let existing: FileFingerprint?
    private let bytes: Data
    public let preview: String

    public static func prepare(path: String, text: String, overwrite: Bool, allowOtherText: Bool = false,
                               expectedVersion: String? = nil, maxBytes: Int = 65_536) throws -> PreparedTextWrite {
        guard path.hasPrefix("/"), !path.utf8.contains(0), path.utf8.count <= 4096,
              (path.lowercased().hasSuffix(".txt") || allowOtherText) else { throw WriteTextError.invalidPath }
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        guard !name.isEmpty, name != ".", name != ".." else { throw WriteTextError.invalidPath }
        let parent: FileTarget
        do { parent = try FileTarget.resolve(url.deletingLastPathComponent().path, allowDirectory: true) }
        catch { throw WriteTextError.invalidPath }
        guard parent.isDirectory else { throw WriteTextError.invalidPath }
        let data = Data(text.utf8)
        guard data.count <= maxBytes else { throw WriteTextError.tooLarge }
        let fd = open(parent.resolvedPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw WriteTextError.io(errno) }
        defer { close(fd) }
        let current = try fingerprint(fd: fd, name: name)
        if current != nil && !overwrite { throw WriteTextError.exists }
        if let expectedVersion {
            let url = URL(fileURLWithPath: parent.resolvedPath).appendingPathComponent(name)
            if expectedVersion.isEmpty {
                guard current == nil, !FileManager.default.fileExists(atPath: url.path) else {
                    throw WriteTextError.changed
                }
            } else {
                guard let existingData = try? Data(contentsOf: url),
                      Self.version(of: existingData) == expectedVersion else {
                    throw WriteTextError.changed
                }
            }
        }
        let resolved = URL(fileURLWithPath: parent.resolvedPath).appendingPathComponent(name).path
        let description = current.map { "Перезаписать файл (\($0.size) байт, mtime \($0.modifiedSec).\($0.modifiedNsec))" } ?? "Создать файл"
        return PreparedTextWrite(parent: parent, name: name, originalPath: path, existing: current,
                                 bytes: data, preview: "\(description):\n\(resolved)\nНовый размер: \(data.count) байт")
    }

    public static func version(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public func write() throws -> Int {
        try Task.checkCancellation()
        do { try parent.revalidate() } catch { throw WriteTextError.changed }
        let dir = open(parent.resolvedPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard dir >= 0 else { throw WriteTextError.io(errno) }
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0, UInt64(info.st_dev) == parent.device, UInt64(info.st_ino) == parent.inode else {
            throw WriteTextError.changed
        }
        guard try currentMatches(dir) else { throw WriteTextError.changed }
        let temp = ".rebeccai-\(UUID().uuidString).tmp"
        let fd = openat(dir, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw WriteTextError.io(errno) }
        defer { close(fd); unlinkat(dir, temp, 0) }
        if existing != nil {
            let source = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard source >= 0 else { throw WriteTextError.changed }
            defer { close(source) }
            let flags = copyfile_flags_t(COPYFILE_METADATA | COPYFILE_XATTR | COPYFILE_ACL)
            guard fcopyfile(source, fd, nil, flags) == 0 else { throw WriteTextError.io(errno) }
        }
        if let existing, fchmod(fd, existing.mode & 0o777) != 0 { throw WriteTextError.io(errno) }
        try bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                try Task.checkCancellation()
                let written = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if written < 0 { if errno == EINTR { continue }; throw WriteTextError.io(errno) }
                guard written > 0 else { throw WriteTextError.io(EIO) }
                offset += written
            }
        }
        guard fsync(fd) == 0 else { throw WriteTextError.io(errno) }
        try Task.checkCancellation()
        do { try parent.revalidate() } catch { throw WriteTextError.changed }
        guard try currentMatches(dir) else { throw WriteTextError.changed }
        if existing != nil {
            guard renameat(dir, temp, dir, name) == 0 else { throw WriteTextError.io(errno) }
        } else {
            guard linkat(dir, temp, dir, name, 0) == 0 else {
                if errno == EEXIST { throw WriteTextError.changed }
                throw WriteTextError.io(errno)
            }
        }
        guard fsync(dir) == 0 else { throw WriteTextError.io(errno) }
        return bytes.count
    }

    private func currentMatches(_ fd: Int32) throws -> Bool {
        do { return try Self.fingerprint(fd: fd, name: name) == existing }
        catch WriteTextError.unsupported { return false }
    }

    private static func fingerprint(fd: Int32, name: String) throws -> FileFingerprint? {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT { return nil }
            throw WriteTextError.io(errno)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw WriteTextError.unsupported }
        return FileFingerprint(info)
    }
}

import Foundation

public enum ObsidianError: Error, LocalizedError, Sendable {
    case unconfigured, invalidFile, outsideVault
    public var errorDescription: String? {
        switch self {
        case .unconfigured: "Укажите путь и имя хранилища Obsidian в настройках."
        case .invalidFile: "Укажите относительный путь к существующей заметке .md."
        case .outsideVault: "Заметка находится за пределами хранилища."
        }
    }
}

public enum ObsidianAction {
    public static func prepare(file: String, context: ToolContext) throws -> PreparedToolAction {
        guard let settings = context.obsidian,
              !settings.vaultPath.isEmpty, !settings.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ObsidianError.unconfigured
        }
        guard !file.hasPrefix("/"), !file.utf8.contains(0), file.count <= 1024,
              !file.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              file.lowercased().hasSuffix(".md") else { throw ObsidianError.invalidFile }
        let root: FileTarget
        let note: FileTarget
        do {
            root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
            guard root.isDirectory else { throw ObsidianError.unconfigured }
            note = try FileTarget.resolve(settings.vaultPath + "/" + file, allowDirectory: false)
        } catch let error as ObsidianError { throw error }
        catch { throw ObsidianError.invalidFile }
        let prefix = root.resolvedPath == "/" ? "/" : root.resolvedPath + "/"
        guard note.resolvedPath.hasPrefix(prefix) else { throw ObsidianError.outsideVault }
        guard let desktop = context.desktopLinks else { throw DesktopLinkError.unavailable }
        let url = try self.url(file: file, settings: settings)
        return PreparedToolAction(preview: "Открыть заметку Obsidian:\n\(note.resolvedPath)\n\(url.absoluteString)") {
            try Task.checkCancellation()
            try root.revalidate()
            try note.revalidate()
            try Task.checkCancellation()
            try await desktop.openURL(url)
            return .object(["urlDispatched": .boolean(true), "url": .string(url.absoluteString),
                            "message": .string("Запрос передан Obsidian; отображение заметки не проверено.")])
        }
    }

    public static func url(file: String, settings: ObsidianSettings) throws -> URL {
        guard !settings.vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ObsidianError.unconfigured
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        guard let vault = settings.vaultName.addingPercentEncoding(withAllowedCharacters: allowed),
              let encodedFile = file.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "obsidian://open?vault=\(vault)&file=\(encodedFile)") else {
            throw ObsidianError.invalidFile
        }
        return url
    }
}

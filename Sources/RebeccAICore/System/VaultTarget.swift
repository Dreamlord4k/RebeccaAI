import Foundation

public enum VaultTarget {
    public static func absolutePath(_ input: String, settings: ObsidianSettings) throws -> String {
        let expanded = DailyTarget.resolveHome(input)
        let parts = expanded.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0 == "." || $0 == ".." }) else { throw ObsidianError.outsideVault }
        let relative: String
        if expanded.hasPrefix("/") {
            let root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
            let roots = [settings.vaultPath, root.resolvedPath].map { $0 == "/" ? "/" : $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            let prefixes = roots.map { $0 == "/" ? "/" : "/" + $0 + "/" }
            guard let prefix = prefixes.first(where: { expanded.hasPrefix($0) }) else { throw ObsidianError.outsideVault }
            relative = String(expanded.dropFirst(prefix.count))
        } else { relative = expanded }
        return try DailyTarget.absolutePath(relative: relative, settings: settings)
    }
}

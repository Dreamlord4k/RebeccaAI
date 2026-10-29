import Foundation

public struct ReadOnlyCommand: Equatable, Sendable {
    public let executable: String
    public let arguments: [String]
}

public enum ShellPolicy {
    public static func parse(_ command: String) -> ReadOnlyCommand? {
        let chars = Array(command)
        var index = 0, tokens: [String] = []
        while index < chars.count {
            while index < chars.count && chars[index] == " " { index += 1 }
            if index == chars.count { break }
            var token = ""
            if chars[index] == "\"" {
                index += 1
                while index < chars.count && chars[index] != "\"" {
                    let c = chars[index]
                    guard c != "\\", c != "$", c != "`", !c.isNewline, !c.isASCIIControl else { return nil }
                    token.append(c); index += 1
                }
                guard index < chars.count, chars[index] == "\"" else { return nil }
                index += 1
                guard index == chars.count || chars[index] == " " else { return nil }
            } else {
                let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./:,-")
                while index < chars.count && chars[index] != " " {
                    guard chars[index].unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
                    token.append(chars[index]); index += 1
                }
            }
            guard !token.isEmpty else { return nil }
            tokens.append(token)
        }
        guard let executable = tokens.first else { return nil }
        let args = Array(tokens.dropFirst())
        switch executable {
        case "ls":
            guard args.isEmpty || args == ["-la"] || (args.count == 2 && args[0] == "-la" && args[1].hasPrefix("/")) else { return nil }
            return ReadOnlyCommand(executable: "/bin/ls", arguments: args)
        case "ps":
            guard args == ["-axo", "pid,pcpu,rss,comm"] else { return nil }
            return ReadOnlyCommand(executable: "/bin/ps", arguments: args)
        case "df":
            guard args == ["-kP", "/"] else { return nil }
            return ReadOnlyCommand(executable: "/bin/df", arguments: args)
        case "mdfind":
            guard args.count == 3, args[0] == "-0", args[1] == "-name",
                  !args[2].contains(where: { "*?[]".contains($0) }) else { return nil }
            return ReadOnlyCommand(executable: "/usr/bin/mdfind", arguments: args)
        default: return nil
        }
    }
}

private extension Character {
    var isASCIIControl: Bool { unicodeScalars.contains { $0.value < 32 || $0.value == 127 } }
}

import Foundation

/// Obsidian daily notes are the task source of truth when the vault is
/// configured. Tasks are top-level Markdown checkboxes; other note content is
/// preserved byte-for-byte except for the task lines we explicitly change.
public enum ObsidianTaskStore {
    public static let maxFileBytes = 512 * 1024
    private static let taskPattern = #"^[-*]\s+\[([ xX>\-])\]\s+(.+?)\s*$"#
    private static let movedPattern = #"\(перенесено на\s+\d{2}\.\d{2}\.\d{2}\)"#

    public static func list(date: String, settings: ObsidianSettings,
                            timeZone: TimeZone = .current) throws -> [TaskItem] {
        let url = try dailyURL(date: date, settings: settings, timeZone: timeZone)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return parse(content: try read(url), date: date)
    }

    public static func add(title: String, date: String, settings: ObsidianSettings,
                           timeZone: TimeZone = .current) throws -> [TaskItem] {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains(where: \.isNewline) else {
            throw TaskServiceError.missingTitle
        }
        let relative = try dailyRelative(date: date, settings: settings, timeZone: timeZone)
        try DailyTarget.ensureFolder(relativePath: relative, settings: settings)
        let url = try absoluteURL(relative: relative, settings: settings)
        let current = FileManager.default.fileExists(atPath: url.path)
            ? try readVersioned(url) : ObsidianContent(text: "", version: "")
        let content = appendTask(current.text, title: clean)
        try write(content, to: url, settings: settings, expectedVersion: current.version)
        return parse(content: content, date: date)
    }

    public static func setCompleted(date: String, numbers: [Int], completed: Bool,
                                    settings: ObsidianSettings,
                                    timeZone: TimeZone = .current,
                                    expectedTargets: [TaskTarget] = []) throws -> [TaskItem] {
        let url = try dailyURL(date: date, settings: settings, timeZone: timeZone)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw TaskServiceError.taskNotFound(numbers.first ?? 1)
        }
        let current = try readVersioned(url)
        let content = current.text
        let tasks = parse(content: content, date: date)
        let selected = try select(numbers, tasks: tasks, expectedTargets: expectedTargets)
        var lines = splitLines(content)
        for task in selected {
            guard let lineNumber = task.lineNumber, lineNumber < lines.count,
                  !task.isMoved else {
                throw TaskServiceError.conflictingTask
            }
            lines[lineNumber] = replacingCheckbox(lines[lineNumber], completed: completed)
        }
        let updated = lines.joined(separator: "\n")
        try write(updated, to: url, settings: settings, expectedVersion: current.version)
        return parse(content: updated, date: date)
    }

    /// Keeps the old task line with a moved marker and adds a fresh unchecked
    /// copy to the target daily note. If the target write fails, the old line is
    /// restored.
    public static func move(numbers: [Int], from: String, to: String,
                            settings: ObsidianSettings,
                            timeZone: TimeZone = .current,
                            expectedTargets: [TaskTarget] = []) throws -> (from: [TaskItem], to: [TaskItem]) {
        guard from != to else { throw TaskServiceError.conflictingTask }
        let oldURL = try dailyURL(date: from, settings: settings, timeZone: timeZone)
        guard FileManager.default.fileExists(atPath: oldURL.path) else {
            throw TaskServiceError.taskNotFound(numbers.first ?? 1)
        }
        let originalOld = try readVersioned(oldURL)
        let oldTasks = parse(content: originalOld.text, date: from)
        let selected = try select(numbers, tasks: oldTasks, expectedTargets: expectedTargets)
        var oldLines = splitLines(originalOld.text)
        let marker = TaskDate.display(to)
        for task in selected {
            guard let lineNumber = task.lineNumber, lineNumber < oldLines.count else {
                throw TaskServiceError.conflictingTask
            }
            guard !task.isMoved else { continue }
            let line = oldLines[lineNumber]
            if line.range(of: movedPattern, options: .regularExpression) == nil {
                oldLines[lineNumber] = line + " (перенесено на \(marker))"
            }
        }
        let markedOld = oldLines.joined(separator: "\n")
        try write(markedOld, to: oldURL, settings: settings, expectedVersion: originalOld.version)
        let markedVersion = PreparedTextWrite.version(of: Data(markedOld.utf8))

        let newURL = try dailyURL(date: to, settings: settings, timeZone: timeZone)
        do {
            try ensureParent(url: newURL, settings: settings)
            let existingNew = FileManager.default.fileExists(atPath: newURL.path)
                ? try readVersioned(newURL) : ObsidianContent(text: "", version: "")
            var newContent = existingNew.text
            for task in selected {
                newContent = appendTask(newContent, title: task.title)
            }
            try write(newContent, to: newURL, settings: settings, expectedVersion: existingNew.version)
            return (parse(content: markedOld, date: from), parse(content: newContent, date: to))
        } catch {
            // Best-effort rollback keeps the source task active if the target
            // daily note could not be written.
            try? write(originalOld.text, to: oldURL, settings: settings, expectedVersion: markedVersion)
            throw error
        }
    }

    private static func select(_ numbers: [Int], tasks: [TaskItem],
                               expectedTargets: [TaskTarget]) throws -> [TaskItem] {
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 > 0 }) else {
            throw TaskServiceError.invalidNumbers
        }
        return try Set(numbers).sorted().map { number in
            guard number <= tasks.count else { throw TaskServiceError.taskNotFound(number) }
            let task = tasks[number - 1]
            if let expected = expectedTargets.first(where: { $0.number == number }) {
                guard expected.title == task.title,
                      expected.lineNumber == task.lineNumber else {
                    throw TaskServiceError.conflictingTask
                }
            }
            return task
        }
    }

    private static func replacingCheckbox(_ line: String, completed: Bool) -> String {
        guard let range = line.range(of: #"\[([ xX>\-])\]"#, options: .regularExpression) else {
            return line
        }
        return line.replacingCharacters(in: range, with: completed ? "[x]" : "[ ]")
    }

    private static func appendTask(_ content: String, title: String) -> String {
        let line = "- [ ] \(title)"
        let lines = splitLines(content)
        let heading = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).lowercased() == "## задачи" }
        if let heading {
            var nextHeading = lines.count
            if heading + 1 < lines.count {
                for index in (heading + 1)..<lines.count {
                    if lines[index].range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil {
                        nextHeading = index
                        break
                    }
                }
            }
            var insertion = nextHeading
            while insertion > heading + 1,
                  lines[insertion - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                insertion -= 1
            }
            var result = lines
            result.insert(line, at: insertion)
            return result.joined(separator: "\n")
        }
        var result = content
        if !result.isEmpty, !result.hasSuffix("\n") { result += "\n" }
        if !result.isEmpty { result += "\n" }
        result += "## Задачи\n\(line)\n"
        return result
    }

    private static func parse(content: String, date: String) -> [TaskItem] {
        var tasks: [TaskItem] = []
        var inFence = false
        for (index, line) in splitLines(content).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            guard !inFence else { continue }
            guard let match = line.range(of: taskPattern, options: .regularExpression) else { continue }
            let text = String(line[match])
            guard let checkbox = text.range(of: #"\[([ xX>\-])\]"#, options: .regularExpression) else {
                continue
            }
            let status = String(text[checkbox]).dropFirst().dropLast()
            let titleStart = text.index(after: checkbox.upperBound)
            let title = String(text[titleStart...]).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            let moved = status == ">" || status == "-"
                || title.range(of: movedPattern, options: .regularExpression) != nil
            let completed = status == "x" || status == "X"
            tasks.append(TaskItem(
                id: "obsidian:\(date):\(tasks.count + 1)",
                title: title,
                date: date,
                isCompleted: completed && !moved,
                order: tasks.count + 1,
                source: .obsidian,
                isMoved: moved,
                lineNumber: index
            ))
        }
        return tasks
    }

    private static func splitLines(_ content: String) -> [String] {
        content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private static func dailyURL(date: String, settings: ObsidianSettings,
                                 timeZone: TimeZone) throws -> URL {
        let relative = try dailyRelative(date: date, settings: settings, timeZone: timeZone)
        return try absoluteURL(relative: relative, settings: settings)
    }

    private static func dailyRelative(date: String, settings: ObsidianSettings,
                                      timeZone: TimeZone) throws -> String {
        guard let day = TaskDate.startOfDay(date, timeZone: timeZone) else {
            throw TaskServiceError.invalidDate(date)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let noon = calendar.date(byAdding: .hour, value: 12, to: day) ?? day
        do {
            return try DailyTarget.relativePath(settings: settings, now: noon, timeZone: timeZone)
        } catch {
            throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
        }
    }

    private static func absoluteURL(relative: String, settings: ObsidianSettings) throws -> URL {
        if let path = try? DailyTarget.absolutePath(relative: relative, settings: settings) {
            return URL(fileURLWithPath: path)
        }
        do {
            let root = try FileTarget.resolve(settings.vaultPath, allowDirectory: true)
            return URL(fileURLWithPath: root.resolvedPath).appendingPathComponent(relative)
        } catch {
            throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
        }
    }

    private static func ensureParent(url: URL, settings: ObsidianSettings) throws {
        let name = url.deletingPathExtension().lastPathComponent
        guard TaskDate.valid(name) else { throw TaskServiceError.invalidDate(name) }
        do {
            let relative = try dailyRelative(date: name, settings: settings, timeZone: .current)
            try DailyTarget.ensureFolder(relativePath: relative, settings: settings)
        } catch let error as TaskServiceError {
            throw error
        } catch {
            throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
        }
    }

    private struct ObsidianContent {
        let text: String
        let version: String
    }

    private static func read(_ url: URL) throws -> String {
        try readVersioned(url).text
    }

    private static func readVersioned(_ url: URL) throws -> ObsidianContent {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = attributes[.size] as? NSNumber else {
                throw TaskServiceError.obsidianUnavailable("не удалось определить размер daily-заметки")
            }
            guard size.uint64Value <= UInt64(maxFileBytes) else { throw TaskServiceError.fileTooLarge }
            let data = try Data(contentsOf: url)
            guard data.count <= maxFileBytes, let text = String(data: data, encoding: .utf8) else {
                throw TaskServiceError.fileTooLarge
            }
            return ObsidianContent(text: text, version: PreparedTextWrite.version(of: data))
        } catch let error as TaskServiceError {
            throw error
        } catch {
            throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
        }
    }

    private static func write(_ content: String, to url: URL, settings: ObsidianSettings,
                              expectedVersion: String) throws {
        do {
            let write = try PreparedTextWrite.prepare(
                path: url.path, text: content, overwrite: true, allowOtherText: true,
                expectedVersion: expectedVersion, maxBytes: maxFileBytes
            )
            _ = try write.write()
        } catch let error as WriteTextError {
            switch error {
            case .changed: throw TaskServiceError.conflictingTask
            case .tooLarge: throw TaskServiceError.fileTooLarge
            default: throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
            }
        } catch {
            throw TaskServiceError.obsidianUnavailable(error.localizedDescription)
        }
    }
}

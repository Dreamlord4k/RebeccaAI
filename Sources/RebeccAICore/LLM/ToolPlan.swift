import Foundation

public enum ToolPlan {
    public static func names(for text: String) -> Set<String> {
        let value = text.lowercased()
        func has(_ terms: [String]) -> Bool { terms.contains { value.contains($0) } }
        var result: Set<String> = []
        if has(["процесс", "нагруз", "памят", "cpu", "ram", "батаре", "диск"]) {
            result.formUnion(["system_stats", "top_processes"])
        }
        if has(["файл", "папк", "каталог", "текст", "заметк", "daily", "obsidian", ".md", ".txt"]) {
            result.formUnion(["find_files", "list_directory", "read_text", "write_text", "create_directory"])
            if has(["откро", "откры", "покажи", "finder"]) { result.formUnion(["obsidian_open", "open_file", "reveal_in_finder"]) }
        }
        if has(["сайт", "ссылк", "http://", "https://", "браузер"]) { result.insert("open_site") }
        if has(["youtube", "ютуб"]) { result.insert("youtube_search") }
        if has(["прилож", "программ", "telegram", "телеграм", "установлен"]) || CommandVerb.containsOpening(value) {
            result.formUnion(["find_apps", "open_app_named", "open_site"])
        }
        if has(["shell", "терминал", "команд", "скрипт"]) { result.insert("run_shell") }
        return result
    }
}

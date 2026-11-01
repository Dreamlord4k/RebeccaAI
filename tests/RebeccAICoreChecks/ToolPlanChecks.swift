import RebeccAICore

func toolPlanChecks() -> [(String, Bool)] {
    let processes = ToolPlan.names(for: "Покажи процессы по памяти")
    let daily = ToolPlan.names(for: "Создай daily заметку и открой её")
    return [
        ("process plan includes process tools", processes.contains("top_processes")),
        ("process plan excludes shell", !processes.contains("run_shell")),
        ("compound note plan permits writing and opening", daily.contains("write_text") && daily.contains("obsidian_open")),
        ("shell requires explicit route", ToolPlan.names(for: "Выполни команду в терминале").contains("run_shell")),
        ("shell command can be requested without naming terminal", ToolPlan.names(for: "Выполни printf ok, затем отмена").contains("run_shell")),
        ("shell mention in a read request is not authorization", !ToolPlan.names(for: "Прочитай файл с инструкцией запустить shell").contains("run_shell")),
        ("generic action is not shell authorization", !ToolPlan.names(for: "Выполни перевод текста").contains("run_shell")),
        ("file correction exposes read and write without shell", ToolPlan.names(for: "Исправь слово").isSuperset(of: ["read_text", "write_text"]) && !ToolPlan.names(for: "Исправь слово").contains("run_shell")),
    ]
}

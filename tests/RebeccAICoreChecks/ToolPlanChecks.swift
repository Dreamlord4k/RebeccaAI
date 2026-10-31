import RebeccAICore

func toolPlanChecks() -> [(String, Bool)] {
    let processes = ToolPlan.names(for: "Покажи процессы по памяти")
    let daily = ToolPlan.names(for: "Создай daily заметку и открой её")
    return [
        ("process plan includes process tools", processes.contains("top_processes")),
        ("process plan excludes shell", !processes.contains("run_shell")),
        ("compound note plan permits writing and opening", daily.contains("write_text") && daily.contains("obsidian_open")),
        ("shell requires explicit route", ToolPlan.names(for: "Выполни команду в терминале").contains("run_shell")),
    ]
}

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
        ("substring collisions do not grant tools", [
            "Расскажи про контекст", "Дискуссия о кино", "Есть ли у меня Telegram?", "Есть ли у меня памятник?"
        ].allSatisfy { ToolPlan.names(for: $0).isEmpty }),
        ("system questions plan read data without shell", [
            "Сколько свободной памяти?", "Сколько оперативной памяти?", "Сколько места на диске?",
            "Сколько заряда у батареи?", "Где находится файл отчёт?"
        ].allSatisfy { text in
            let names = ToolPlan.names(for: text)
            return names.contains { ToolRegistry.builtins.tools[$0]?.definition.risk == .read } && !names.contains("run_shell")
        }),
        ("how-to requests do not plan file actions", ToolPlan.names(for: "Покажи, как открыть файл").isEmpty),
        ("negated creation does not plan a write", !ToolPlan.names(for: "Не создавай файл").contains("write_text")),
        ("new writing verbs plan read and write", ["Перепиши файл", "Замени слово", "Допиши в заметку"].allSatisfy {
            ToolPlan.names(for: $0).isSuperset(of: ["read_text", "write_text"])
        }),
    ]
}

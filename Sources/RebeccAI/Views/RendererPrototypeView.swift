import SwiftUI

/// Local Foundation baseline; the separate SwiftMath probe is not linked into the app.
struct RendererPrototypeView: View {
    @Binding var streaming: Bool
    let onBack: () -> Void

    private var source: String {
        let complete = """
        Привет, **мир**. Ссылка: [пример](https://example.com).

        - Первый пункт
        - Второй пункт

        | Имя | Значение |
        | --- | --- |
        | CPU | 34% |

        Формула: $E=mc^2$ и $$\\frac{1}{2}$$

        ```swift
        let value = 42
        ```

        <script>alert(1)</script>
        """
        return streaming ? String(complete.prefix(complete.count - 25)) + "\nНезакрытый **текст" : complete
    }

    private var parsed: AttributedString? {
        try? AttributedString(markdown: source,
                              options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("К галерее", action: onBack)
                Toggle("Незавершённый поток", isOn: $streaming).toggleStyle(.switch)
            }
            Text("Системный Markdown: проверка, не рабочий чат")
                .font(.headline)
            Text("Формулы здесь остаются исходным текстом. Ссылки в прототипе отключены.")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.8))
            HStack(alignment: .top, spacing: 16) {
                sample("Исходник", text: Text(source))
                sample("Foundation", text: parsed.map(Text.init) ?? Text(source))
            }
            Text("SwiftMath проверяется отдельно: нативное изображение формулы, без сети и WebView.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
        }.environment(\.openURL, OpenURLAction { _ in .discarded })
    }

    private func sample(_ title: String, text: Text) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ScrollView { text.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                .font(.system(size: 14)).padding(12)
                .frame(maxWidth: .infinity, minHeight: 420, alignment: .topLeading)
                .background(Color(red: 0.06, green: 0.08, blue: 0.13), in: RoundedRectangle(cornerRadius: 8))
        }.frame(maxWidth: .infinity)
    }
}

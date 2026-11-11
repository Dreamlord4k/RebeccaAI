import RebeccAICore
import SwiftUI

struct MathGalleryView: View {
    let onBack: () -> Void
    private let theme = InterfaceTheme(palette: nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button("К галерее", action: onBack)
            Text("MATH1 · проверка формул, матриц и пределов").font(.headline)
            Text("Обычный ответ в чате: вычисленный результат отдельно от объяснения.")
                .foregroundStyle(theme.secondaryText)
            ChatMessageView(
                source: """
                Предел:
                $$
                \\lim_{x \\to 0} \\frac{\\sin x}{x} = 1
                $$

                Матрица:
                $$
                \\begin{bmatrix} 1 & 2 \\\\ 3 & 4 \\end{bmatrix}^{-1}
                = \\begin{bmatrix} -2 & 1 \\\\ \\frac{3}{2} & -\\frac{1}{2} \\end{bmatrix}
                $$

                Интеграл:
                $$
                \\int_0^3 x^2\\,dx = 9
                $$

                Приближённо: $\\sqrt{2} \\approx 1.4142135623$.
                """,
                theme: theme,
                openLink: { _ in }
            )
            .padding(12)
            .background(theme.fieldBackground, in: RoundedRectangle(cornerRadius: 8))
            Text("Проверяется: LaTeX без отдельной кнопки, кириллица, матрицы и пределы.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            Spacer()
        }
        .padding(24)
        .background(theme.background)
        .foregroundStyle(theme.text)
    }
}

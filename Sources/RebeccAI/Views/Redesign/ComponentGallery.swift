import SwiftUI

struct ComponentGallery: View {
    var packRoot: URL?
    private var t: DesignTokens { .current }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("КОМПОНЕНТЫ / V8").font(InterfaceTypography.shared.mono(12, weight: 500)).tracking(2.6)
            Hairline()
            HStack(spacing: 30) {
                ForEach(PixelMarkState.allCases, id: \.rawValue) { state in
                    VStack(spacing: 10) {
                        PixelMark(directory: packRoot, state: state, size: 32)
                        Text(state.rawValue).font(InterfaceTypography.shared.mono(10))
                    }
                }
            }
            HStack {
                Button("Сохранить") {}.buttonStyle(TokenButtonStyle(primary: true))
                Button("Отмена") {}.buttonStyle(TokenButtonStyle())
                Button("Удалить") {}.buttonStyle(TokenButtonStyle(danger: true))
                Button("Недоступно") {}.buttonStyle(TokenButtonStyle()).disabled(true)
            }
            HStack(spacing: 12) {
                ForEach(TokenButtonVisualState.allCases, id: \.rawValue) { state in
                    TokenButtonFace(state: state) { Text(state.rawValue) }
                }
            }
            HStack(alignment: .top) {
                bubble("Собрала заметки. Три задачи и один дедлайн — 18:00.", mine: false)
                bubble("Добавь в бриф пункт про ревью PR.", mine: true)
            }
            ComposerShell {
                HStack {
                    Text("Напишите сообщение").font(InterfaceTypography.shared.body(15, weight: 600))
                        .foregroundStyle(t.color("color.text.dim"))
                    Spacer()
                    Image(systemName: "arrow.up").frame(width: 26, height: 24)
                        .background(t.color("composer.send.fill"))
                        .foregroundStyle(t.color("composer.send.glyph"))
                }
            }
            HStack {
                Rectangle().stroke(t.color("actions.mark.stroke"), lineWidth: 1).frame(width: 7, height: 7)
                Text("READ_TEXT").foregroundStyle(t.color("actions.colors.tool"))
                Text("~/Documents/daily.md").foregroundStyle(t.color("actions.colors.arg"))
                Spacer()
                Text("42 МС").foregroundStyle(t.color("actions.colors.state"))
            }.font(InterfaceTypography.shared.mono(10)).frame(height: 26)
            Text("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ · № — ° · https://example.com")
                .font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.color("color.text.secondary"))
            Spacer(minLength: 0)
        }.padding(24).foregroundStyle(t.color("color.text.primary"))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .panelSurface().tint(t.color("color.accent.teal"))
    }
    private func bubble(_ text: String, mine: Bool) -> some View {
        Text(text).font(InterfaceTypography.shared.body(15, weight: 600)).lineSpacing(5)
            .foregroundStyle(t.color(mine ? "messages.mine.text" : "messages.voice.text"))
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: 340, alignment: .leading)
            .background(t.color(mine ? "messages.mine.fill" : "messages.voice.fill"), in: BubbleShape(mine: mine))
            .overlay(BubbleShape(mine: mine).stroke(t.color(mine ? "messages.mine.stroke" : "messages.voice.stroke"), lineWidth: 1))
    }
}

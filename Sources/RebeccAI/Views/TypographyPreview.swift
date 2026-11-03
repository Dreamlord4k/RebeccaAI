import SwiftUI

struct TypographyGallery: View {
    let onBack: () -> Void
    @Binding var variant: InterfaceTypographyVariant

    var body: some View {
        let typography = InterfaceTypography.shared
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("К галерее", action: onBack)
                Spacer()
                Text("U7.2.01 · выбор типографики")
                    .font(typography.body(13, weight: 500))
                    .foregroundStyle(PreviewPalette.telemetry)
            }
            if !typography.isReady {
                Text("Шрифты не загружены: \(typography.loadErrors.joined(separator: " "))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PreviewPalette.danger)
            }
            Text("Заголовки: Russo One или Rubik Mono One. Текст: Rubik 400, 16 pt; служебные строки 13–14 pt.")
                .font(typography.body(14))
                .foregroundStyle(PreviewPalette.muted)
            HStack(spacing: 12) {
                headerSwatch(.a, typography: typography)
                headerSwatch(.b, typography: typography)
            }
            Picker("Вариант", selection: $variant) {
                ForEach(InterfaceTypographyVariant.allCases) { item in
                    Text(item.shortTitle).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 420)
            ScrollView {
                TypographyPreviewCard(variant: variant)
                    .padding(.bottom, 16)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PreviewPalette.background)
        .foregroundStyle(.white)
    }

    private func headerSwatch(_ variant: InterfaceTypographyVariant,
                              typography: InterfaceTypography) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(variant.shortTitle)
                .font(typography.body(12, weight: 500))
                .foregroundStyle(PreviewPalette.telemetry)
            Text("ЦЕНТР УПРАВЛЕНИЯ")
                .font(typography.header(18, variant: variant))
                .foregroundStyle(PreviewPalette.primary)
            Text("АБВ Ёё 0123456789 № — °")
                .font(typography.body(13))
                .foregroundStyle(PreviewPalette.muted)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PreviewPalette.panel)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(PreviewPalette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct TypographyPreviewCard: View {
    let variant: InterfaceTypographyVariant

    var body: some View {
        let typography = InterfaceTypography.shared
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("ВАРИАНТ \(variant.rawValue.uppercased()) · \(variant.headerFamily)")
                    .font(typography.header(18, variant: variant))
                    .foregroundStyle(PreviewPalette.primary)
                Spacer()
                Text("Rubik 400 · 16 / 14 / 13 pt")
                    .font(typography.body(12))
                    .foregroundStyle(PreviewPalette.muted)
            }
            HStack(alignment: .top, spacing: 14) {
                centerPanel(typography)
                chatPanel(typography)
            }
        }
        .padding(18)
        .frame(width: 840, alignment: .topLeading)
        .background(PreviewPalette.background)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(PreviewPalette.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.white)
    }

    private func centerPanel(_ typography: InterfaceTypography) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ЦЕНТР УПРАВЛЕНИЯ")
                .font(typography.header(18, variant: variant))
                .foregroundStyle(PreviewPalette.primary)
            Text("RebeccAI · локальный помощник")
                .font(typography.body(13))
                .foregroundStyle(PreviewPalette.muted)
            Text("МОДЕЛЬ qwen3:8b · CPU 34% · RAM 8 / 16 ГБ")
                .font(typography.body(13, weight: 500).monospacedDigit())
                .foregroundStyle(PreviewPalette.telemetry)
            divider
            Text("РАЗДЕЛЫ")
                .font(typography.header(13, variant: variant))
                .foregroundStyle(PreviewPalette.telemetry)
            ForEach(["Модель", "Поведение", "Персонаж", "Инструменты"], id: \.self) { item in
                HStack(spacing: 7) {
                    Image(systemName: item == "Модель" ? "slider.horizontal.3" : "circle")
                        .font(.system(size: 10))
                    Text(item).font(typography.body(14, weight: item == "Модель" ? 500 : 400))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(item == "Модель" ? PreviewPalette.primary : PreviewPalette.muted)
            }
            divider
            Text("ИМЯ МОДЕЛИ")
                .font(typography.body(13, weight: 500))
                .foregroundStyle(PreviewPalette.telemetry)
            HStack {
                Text("qwen3:8b").font(typography.body(16))
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(PreviewPalette.field, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PreviewPalette.primary, lineWidth: 1))
            Text("Неверное значение контекста")
                .font(typography.body(13))
                .foregroundStyle(PreviewPalette.danger)
            HStack {
                Spacer()
                actionLabel("Отмена", typography: typography)
                actionLabel("Сохранить", typography: typography, highlighted: true)
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .topLeading)
        .background(PreviewPalette.panel)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private func chatPanel(_ typography: InterfaceTypography) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ЧАТ")
                .font(typography.header(18, variant: variant))
                .foregroundStyle(PreviewPalette.primary)
            message("Проверь, пожалуйста, длинный путь и символы: https://example.com/очень/длинный/путь?query=Ёжик&номер=№42 — 21°.",
                    typography: typography, user: true)
            message("Готово. Файл «notes/длинное-имя-файла-с-кириллицей.md» прочитан. В строке №7 указано 21° — это не ошибка. Ёлка, ёжик и объём остаются читаемыми на 16 pt.",
                    typography: typography, user: false)
            Text("ИНСТРУМЕНТ · read_text: данные получены")
                .font(typography.body(13))
                .foregroundStyle(PreviewPalette.muted)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PreviewPalette.panel, in: RoundedRectangle(cornerRadius: 6))
            Text("ПЕЧАТАЕТ…")
                .font(typography.body(13, weight: 500))
                .foregroundStyle(PreviewPalette.telemetry)
            HStack(spacing: 0) {
                Text("Напиши ").font(typography.body(16))
                Text("короткий").font(typography.body(16)).background(PreviewPalette.selection)
                Text(" итог").font(typography.body(16))
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(PreviewPalette.field, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PreviewPalette.border, lineWidth: 1))
            VStack(alignment: .leading, spacing: 6) {
                Text("Подтвердите действие")
                    .font(typography.header(16, variant: variant))
                    .foregroundStyle(PreviewPalette.secondary)
                Text("run_shell · printf ok")
                    .font(typography.body(13))
                    .foregroundStyle(PreviewPalette.muted)
                HStack {
                    Spacer()
                    actionLabel("Отмена", typography: typography)
                    actionLabel("Разрешить", typography: typography, highlighted: true)
                }
            }
            .padding(10)
            .background(PreviewPalette.panel, in: RoundedRectangle(cornerRadius: 7))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func message(_ text: String, typography: InterfaceTypography, user: Bool) -> some View {
        HStack {
            if user { Spacer(minLength: 18) }
            Text(text)
                .font(typography.body(InterfaceTypeScale.chat))
                .padding(9)
                .background((user ? PreviewPalette.secondary : PreviewPalette.primary).opacity(0.18),
                            in: RoundedRectangle(cornerRadius: 7))
            if !user { Spacer(minLength: 18) }
        }
    }

    private func actionLabel(_ title: String, typography: InterfaceTypography,
                             highlighted: Bool = false) -> some View {
        Text(title)
            .font(typography.body(13, weight: 500))
            .foregroundStyle(highlighted ? PreviewPalette.primary : PreviewPalette.muted)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background((highlighted ? PreviewPalette.primary : PreviewPalette.muted).opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5)
                .stroke((highlighted ? PreviewPalette.primary : PreviewPalette.muted).opacity(0.55), lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(PreviewPalette.border).frame(height: 1)
    }
}

private enum PreviewPalette {
    static let background = Color(red: 0.063, green: 0.078, blue: 0.125)
    static let panel = Color(red: 0.09, green: 0.11, blue: 0.17)
    static let field = Color(red: 0.07, green: 0.09, blue: 0.14)
    static let border = Color.white.opacity(0.18)
    static let primary = Color(red: 0.37, green: 1.0, blue: 0.82)
    static let secondary = Color(red: 1.0, green: 0.31, blue: 0.80)
    static let telemetry = Color(red: 1.0, green: 0.47, blue: 0.40)
    static let danger = Color(red: 1.0, green: 0.24, blue: 0.30)
    static let muted = Color.white.opacity(0.74)
    static let selection = primary.opacity(0.28)
}

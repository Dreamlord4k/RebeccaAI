import SwiftUI

// Illustrative compositions for choosing a direction; controls are not functional.
struct U8ConceptGallery: View {
    @Binding var variant: Int
    let onBack: () -> Void
    private let theme = InterfaceTheme(palette: nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("К галерее", action: onBack)
                Picker("Вариант", selection: $variant) {
                    Text("A · Рабочая станция").tag(0)
                    Text("B · Панели спутника").tag(1)
                }.pickerStyle(.segmented).frame(width: 440)
            }
            Text("Концепция: пример содержимого, элементы не управляют приложением")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    center
                    HStack(alignment: .top, spacing: 14) {
                        chat.frame(maxWidth: .infinity)
                        hud.frame(width: 230)
                    }
                }.padding(.bottom, 12)
            }
        }
    }

    private var center: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Центр управления").font(.system(size: 15, weight: .semibold))
                    .padding(.bottom, 8)
                Label("Персонаж", systemImage: "person.crop.square")
                    .foregroundStyle(theme.primary)
                Label("Модель", systemImage: "cpu")
                Label("Сайты", systemImage: "globe")
                Label("Тихий режим", systemImage: "moon")
                Label("Система", systemImage: "gearshape")
                Spacer(minLength: 0)
                Text("qwen3:8b · офлайн").font(.system(size: 11)).foregroundStyle(theme.telemetry)
            }
            .font(.system(size: 13)).frame(width: variant == 0 ? 180 : 165, alignment: .leading)
            .padding(16).frame(maxHeight: .infinity, alignment: .topLeading)
            .background(variant == 0 ? Color.white.opacity(0.035) : .clear)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Персонаж").font(.system(size: 21, weight: .semibold))
                    Spacer()
                    Text("Нагрузка: 4/4").font(.system(size: 12)).foregroundStyle(theme.telemetry)
                }
                HStack { Text("Живость"); Spacer(); Text("2").foregroundStyle(theme.primary) }
                Capsule().fill(Color.white.opacity(0.17)).frame(height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(theme.primary).frame(width: 110, height: 4) }
                Divider().overlay(.white.opacity(0.15))
                HStack { Text("Поверх полноэкранных приложений"); Spacer(); Text("Выкл.").foregroundStyle(.white.opacity(0.7)) }
                Text("Как к вам обращаться").padding(.top, 2)
                Text("По одному на строку или через запятую")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.3)).frame(height: 32)
                HStack { Spacer(); Text("Отмена").foregroundStyle(theme.primary); Text("Сохранить").foregroundStyle(theme.secondary) }
                    .font(.system(size: 12, weight: .medium))
            }
            .font(.system(size: 13)).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 300)
        .background(surface, in: RoundedRectangle(cornerRadius: variant == 0 ? 10 : 18))
    }

    private var chat: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Чат").font(.system(size: 16, weight: .semibold)); Spacer(); Text("Модель загружена").font(.system(size: 11)).foregroundStyle(theme.primary) }
            Divider().overlay(.white.opacity(0.12))
            Text("Покажи состояние системы").foregroundStyle(.white.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text("Процессор загружен на 34%, память — 8 из 16 ГБ. Всё спокойно.")
                .fixedSize(horizontal: false, vertical: true)
                .padding(variant == 0 ? 0 : 10)
                .background(variant == 0 ? .clear : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            Spacer(minLength: 4)
            HStack { Text("Сообщение").foregroundStyle(.white.opacity(0.7)); Spacer(); Image(systemName: "arrow.up.circle.fill").foregroundStyle(theme.secondary) }
                .padding(10).background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
        }
        .font(.system(size: 13)).padding(16).frame(height: 206)
        .background(surface, in: RoundedRectangle(cornerRadius: variant == 0 ? 10 : 18))
    }

    private var hud: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Система").font(.system(size: 16, weight: .semibold))
            metric("CPU", "34%", 0.34)
            metric("RAM", "8 / 16 ГБ", 0.5)
            HStack { Text("Диск"); Spacer(); Text("180 / 500 ГБ") }
            Spacer(minLength: 0)
            Text("Температура: нормально").font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
        }
        .font(.system(size: 12)).padding(16).frame(height: 206)
        .background(surface, in: RoundedRectangle(cornerRadius: variant == 0 ? 10 : 18))
    }

    private func metric(_ name: String, _ value: String, _ ratio: CGFloat) -> some View {
        VStack(spacing: 5) {
            HStack { Text(name); Spacer(); Text(value).foregroundStyle(theme.telemetry) }
            GeometryReader { proxy in
                Capsule().fill(Color.white.opacity(0.12))
                    .overlay(alignment: .leading) { Capsule().fill(theme.telemetry).frame(width: proxy.size.width * ratio) }
            }.frame(height: 3)
        }
    }

    private var surface: Color {
        variant == 0 ? Color(red: 0.055, green: 0.075, blue: 0.13) : Color(red: 0.075, green: 0.10, blue: 0.17)
    }
}

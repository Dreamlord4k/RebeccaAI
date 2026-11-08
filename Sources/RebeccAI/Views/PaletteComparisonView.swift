import SwiftUI

struct PaletteComparisonView: View {
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("К галерее", action: onBack)
            Text("Сравнение палитр").font(.headline)
            Text("Примеры центра, чата и HUD; элементы здесь не управляют приложением.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
            HStack(alignment: .top, spacing: 16) {
                PaletteSample(title: "A · коралл и ледяной голубой", second: Color(red: 143/255, green: 232/255, blue: 242/255))
                PaletteSample(title: "B · коралл и сиреневый", second: Color(red: 204/255, green: 184/255, blue: 1))
            }
        }
    }
}

private struct PaletteSample: View {
    let title: String
    let second: Color
    private let coral = Color(red: 1, green: 120/255, blue: 102/255)
    private let background = Color(red: 16/255, green: 20/255, blue: 33/255)
    private let field = Color(red: 10/255, green: 14/255, blue: 23/255)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Центр").font(.system(size: 14, weight: .semibold))
                        Text("Персонаж").foregroundStyle(second)
                        Text("Модель").foregroundStyle(.white.opacity(0.8))
                        Text("Система").foregroundStyle(.white.opacity(0.8))
                    }.frame(width: 100, alignment: .leading)
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Персонаж").font(.system(size: 15, weight: .semibold))
                        HStack { Text("Живость"); Spacer(); Text("2").foregroundStyle(coral) }
                        Capsule().fill(.white.opacity(0.16)).frame(height: 4)
                            .overlay(alignment: .leading) { Capsule().fill(coral).frame(width: 70, height: 4) }
                        Text("Как к тебе обращаться")
                        Text("Имя").foregroundStyle(.white.opacity(0.72)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).background(field, in: RoundedRectangle(cornerRadius: 6))
                        HStack { Spacer(); label("Отмена", color: second); label("Сохранить", color: coral) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(14).frame(height: 235, alignment: .top)
                .background(background, in: RoundedRectangle(cornerRadius: 10))
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Чат").font(.system(size: 14, weight: .semibold))
                    Text("Покажи состояние системы").foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text("CPU — 34%, память — 8 из 16 ГБ.")
                    Spacer(minLength: 0)
                    HStack { Text("Сообщение").foregroundStyle(.white.opacity(0.72)); Spacer(); Image(systemName: "arrow.up.circle.fill").foregroundStyle(coral) }
                        .padding(8).background(field, in: RoundedRectangle(cornerRadius: 6))
                }.padding(12).frame(maxWidth: .infinity, minHeight: 175, alignment: .topLeading)
                    .background(background, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 10) {
                    Text("Система").font(.system(size: 14, weight: .semibold))
                    Text("CPU  34%").foregroundStyle(coral)
                    Text("RAM  8 / 16 ГБ").foregroundStyle(coral)
                    Text("Диск  180 ГБ").foregroundStyle(.white.opacity(0.8))
                }.padding(12).frame(width: 125, height: 175, alignment: .topLeading)
                    .background(background, in: RoundedRectangle(cornerRadius: 10))
            }
        }.font(.system(size: 12)).foregroundStyle(.white)
    }

    private func label(_ title: String, color: Color) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
    }
}

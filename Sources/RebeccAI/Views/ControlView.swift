import SwiftUI

struct ControlView: View {
    var body: some View {
        ZStack {
            Color(red: 0.03, green: 0.10, blue: 0.15).opacity(0.36)
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.cyan)
                    Text("RebeccAI")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Text("Центр управления")
                    .font(.headline)
                    .foregroundStyle(.cyan)
                Spacer()
                Text("Пока тихо.")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Каркас помощника запущен. Настройки и функции появятся на следующих этапах.")
                    .foregroundStyle(.white.opacity(0.8))
                Text("Локальное приложение · macOS")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

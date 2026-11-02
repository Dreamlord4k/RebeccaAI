import SwiftUI

struct MascotHUDView: View {
    @ObservedObject var services: ToolServices
    @ObservedObject var metrics: MenuMetricsModel
    let openCenter: () -> Void

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        InterfaceCard(theme: theme) {
            VStack(alignment: .leading, spacing: 9) {
                Text("ТЕЛЕМЕТРИЯ").font(.system(size: 12, weight: .bold, design: .monospaced))
                Text(services.stressLabel).font(.caption)
                row("CPU", metrics.cpu)
                row("RAM", metrics.memory)
                row("ДИСК", metrics.disk)
                row("ТЕПЛО", metrics.thermal)
                Button("Открыть центр управления", action: openCenter)
                    .padding(.top, 4)
            }.foregroundStyle(theme.telemetry)
        }.padding(4)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.system(size: 11, design: .monospaced))
    }
}

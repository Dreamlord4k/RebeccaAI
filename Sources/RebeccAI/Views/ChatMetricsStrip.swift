import SwiftUI
import RebeccAICore

struct ChatMetricsStrip: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var services: ToolServices
    let theme: InterfaceTheme

    var body: some View {
        let requested = chat.estimatedContextLimit ?? services.settings?.model.contextTokens ?? ModelSettings().contextTokens
        VStack(alignment: .leading, spacing: 7) {
            Text("КОНТЕКСТ").font(.system(size: 9, weight: .bold, design: .monospaced))
            Text(chat.estimatedContext.map { "≈\($0) / \(requested)" } ?? "≈ — / \(requested)")
                .font(.system(size: 10, design: .monospaced)).monospacedDigit()
            GeometryReader { geometry in
                ZStack(alignment: .bottom) {
                    Rectangle().fill(theme.telemetry.opacity(0.15))
                    if let estimate = chat.estimatedContext, requested > 0 {
                        Rectangle().fill(theme.telemetry).frame(height: geometry.size.height * min(1, max(0, CGFloat(estimate) / CGFloat(requested))))
                    }
                }
            }.frame(width: 8).frame(maxHeight: 100)
                .accessibilityLabel("Оценка контекста \(chat.estimatedContext.map(String.init) ?? "нет данных") из \(requested)")
            if let actual = services.runningContextTokens, actual != requested,
               services.runningContextModelName == (chat.requestModelName ?? services.settings?.model.name) {
                Text("Сервер: \(actual)").font(.system(size: 9, design: .monospaced))
            }
            Divider()
            if chat.busy {
                Text("ТЕКУЩИЙ").font(.system(size: 9, weight: .bold, design: .monospaced))
                Text("Вход: \(chat.currentTelemetry?.promptTokens.map(String.init) ?? "—")")
                Text("Выход: \(chat.currentTelemetry?.generatedTokens.map(String.init) ?? "—")")
                Text(chat.currentTelemetry?.tokensPerSecond.map { String(format: "%.1f ток/с", $0) } ?? "Измеряется…")
                Divider()
            }
            Text("ПОСЛ. ОТВЕТ").font(.system(size: 9, weight: .bold, design: .monospaced))
            Text("Вход: \(chat.lastTelemetry?.promptTokens.map(String.init) ?? "—")")
            Text("Выход: \(chat.lastTelemetry?.generatedTokens.map(String.init) ?? "—")")
            Text(chat.lastTelemetry?.tokensPerSecond.map { String(format: "%.1f ток/с", $0) } ?? "— ток/с")
            ChatSpeedGraph(values: chat.speedHistory).frame(height: 28)
                .accessibilityLabel("Скорость по последним ответам")
            Text("ПО ОТВЕТАМ").font(.system(size: 9, design: .monospaced))
            Spacer(minLength: 0)
        }
        .font(.system(size: 10, design: .monospaced)).monospacedDigit()
        .foregroundStyle(theme.telemetry)
        .frame(width: 96, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

private struct ChatSpeedGraph: View {
    let values: [Double]
    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let maximum = values.max(), maximum > 0 else { return }
            var path = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                                    y: size.height * (1 - CGFloat(value / maximum)))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .foreground, lineWidth: 1)
        }
    }
}

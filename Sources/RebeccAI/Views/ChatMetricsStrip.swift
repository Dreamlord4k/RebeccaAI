import SwiftUI
import RebeccAICore

struct ChatMetricsStrip: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var services: ToolServices
    let theme: InterfaceTheme

    var body: some View {
        let typography = InterfaceTypography.shared
        let label = typography.body(13, weight: 500)
        let value = typography.body(13)
        let requested = chat.estimatedContextLimit ?? services.settings?.model.contextTokens ?? ModelSettings().contextTokens
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("КОНТЕКСТ").font(label)
                Text(chat.estimatedContext.map { "≈\($0) / \(requested)" } ?? "≈ — / \(requested)")
                    .font(value).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                if let plan = chat.contextEstimate {
                    Text("system \(plan.systemTokens) · tools \(plan.toolsTokens)")
                        .font(value).fixedSize(horizontal: false, vertical: true)
                    Text("current \(plan.currentTokens) · recent \(plan.recentTokens)")
                        .font(value).fixedSize(horizontal: false, vertical: true)
                    if plan.summaryUsed {
                        Text("summary \(plan.summaryTokens)").font(value)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if plan.omittedTurns > 0 {
                        Text("сокращено ходов: \(plan.omittedTurns)").font(value)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(theme.telemetry.opacity(0.15))
                        if let estimate = chat.estimatedContext, requested > 0 {
                            Rectangle().fill(theme.telemetry).frame(height: geometry.size.height * min(1, max(0, CGFloat(estimate) / CGFloat(requested))))
                        }
                    }
                }.frame(width: 8).frame(maxHeight: 80)
                    .accessibilityLabel("Оценка контекста \(chat.estimatedContext.map(String.init) ?? "нет данных") из \(requested)")
                if let actual = services.runningContextTokens, actual != requested,
                   services.runningContextModelName == (chat.requestModelName ?? services.settings?.model.name) {
                    Text("Сервер: \(actual)").font(value).fixedSize(horizontal: false, vertical: true)
                }
                if let decision = chat.thinkingDecision {
                    Divider()
                    Text("РЕЖИМ · \(decision.enabled ? "ПОДУМАТЬ" : "БЫСТРО")").font(label)
                    Text("Источник: \(decision.origin.title)").font(value)
                        .fixedSize(horizontal: false, vertical: true)
                    if decision.requested != decision.enabled {
                        Text(decision.requested
                             ? "Запрошено думать, но модель не поддерживает"
                             : "Запрошено быстро")
                            .font(value).fixedSize(horizontal: false, vertical: true)
                    }
                    if !decision.reasons.isEmpty {
                        Text("Причины: \(decision.reasons.joined(separator: ", "))").font(value)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                if chat.busy {
                    Text("ТЕКУЩИЙ").font(label)
                    Text("Вход: \(chat.currentTelemetry?.promptTokens.map(String.init) ?? "—")").font(value)
                    Text("Выход: \(chat.currentTelemetry?.generatedTokens.map(String.init) ?? "—")").font(value)
                    Text(chat.currentTelemetry?.tokensPerSecond.map { String(format: "%.1f ток/с", $0) } ?? "Измеряется…")
                        .font(value).fixedSize(horizontal: false, vertical: true)
                    Divider()
                }
                Text("ПОСЛ. ОТВЕТ").font(label)
                Text("Вход: \(chat.lastTelemetry?.promptTokens.map(String.init) ?? "—")").font(value)
                Text("Выход: \(chat.lastTelemetry?.generatedTokens.map(String.init) ?? "—")").font(value)
                Text(chat.lastTelemetry?.tokensPerSecond.map { String(format: "%.1f ток/с", $0) } ?? "— ток/с")
                    .font(value).fixedSize(horizontal: false, vertical: true)
                ChatSpeedGraph(values: chat.speedHistory).frame(height: 28)
                    .accessibilityLabel("Скорость по последним ответам")
                Text("ПО ОТВЕТАМ").font(label)
            }
        }
        .scrollIndicators(.hidden)
        .monospacedDigit()
        .foregroundStyle(theme.telemetry)
        .frame(width: 112, alignment: .leading)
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

import SwiftUI

struct MascotHUDView: View {
    @ObservedObject var services: ToolServices
    @ObservedObject var metrics: MenuMetricsModel
    let openCenter: () -> Void

    var body: some View {
        let theme = InterfaceTheme(palette: services.characterPalette)
        let typography = InterfaceTypography.shared
        InterfaceCard(theme: theme, accent: theme.stressAccent(services.stressLevel), glitch: services.interfaceGlitch) {
            VStack(alignment: .leading, spacing: 6) {
                Text("ТЕЛЕМЕТРИЯ").font(typography.header(16))
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(services.stressLabel).font(typography.body(13, weight: 500))
                            .foregroundStyle(theme.stressAccent(services.stressLevel))
                            .fixedSize(horizontal: false, vertical: true)
                        if !services.stressDetails.isEmpty {
                            Text(services.stressDetails).font(typography.body(12))
                                .foregroundStyle(theme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !services.quietStatus.isEmpty {
                            Text(services.quietStatus).font(typography.body(13))
                                .foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
                        }

                        sectionTitle("РЕБЕККА", typography)
                        gauge("CPU", metrics.appCPU, ratio: metrics.appCPURatio,
                              samples: metrics.history.samples, value: \.appCPU)
                            .accessibilityLabel("CPU Ребекки: \(metrics.appCPU). \(metrics.appCPUDetail)")
                        row("RAM", metrics.appMemory)
                            .accessibilityLabel("RAM Ребекки: \(metrics.appMemory). \(metrics.appMemoryDetail)")
                        row("GPU", metrics.appGPU)
                            .accessibilityLabel("GPU Ребекки: \(metrics.appGPU). \(metrics.appGPUDetail)")
                        detail(metrics.appCPUDetail, typography, theme)
                        detail(metrics.appMemoryDetail, typography, theme)
                        detail(metrics.appGPUDetail, typography, theme)

                        sectionTitle("OLLAMA · ОБЩИЙ BACKEND", typography)
                        row("CPU модели", metrics.modelCPU)
                            .accessibilityLabel("CPU Ollama: \(metrics.modelCPU). \(metrics.modelProcessDetail)")
                        row("RAM модели", metrics.modelRAM)
                            .accessibilityLabel("RAM Ollama: \(metrics.modelRAM). \(metrics.modelProcessDetail)")
                        if !metrics.modelMemoryEstimate.isEmpty {
                            Text(metrics.modelMemoryEstimate).font(typography.body(13))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        detail(metrics.modelProcessDetail, typography, theme)

                        sectionTitle("СИСТЕМА", typography)
                        gauge("CPU Mac", metrics.cpu, ratio: metrics.cpuRatio,
                              samples: metrics.history.samples, value: \.cpu)
                        gauge("RAM Mac", metrics.memory, ratio: metrics.memoryRatio,
                              samples: metrics.history.samples, value: \.memory)
                        row("Давление памяти", metrics.memoryPressure)
                        row("Swap", metrics.swap)
                        row("Тепловое состояние", metrics.thermal)
                        detail(metrics.thermalDetail, typography, theme)
                        row("GPU (общий)", metrics.gpu).accessibilityLabel(metrics.gpuDetail)
                        detail(metrics.gpuDetail, typography, theme)
                        row("Диск занято", metrics.disk)
                        Text("Графики — последние 60 с").font(typography.body(13))
                    }
                }
                Divider()
                row("Ollama", serverStatus)
                row("Модель", modelStatus)
                Button("Открыть центр управления", action: openCenter)
                    .buttonStyle(InterfaceButtonStyle(color: theme.secondary))
            }.foregroundStyle(theme.telemetry)
        }.padding(4)
            .overlay(InterfaceScanlines().clipShape(CutCornerShape()))
    }

    private func sectionTitle(_ title: String, _ typography: InterfaceTypography) -> some View {
        Text(title).font(typography.body(12, weight: 600)).padding(.top, 3)
    }

    private func detail(_ text: String, _ typography: InterfaceTypography, _ theme: InterfaceTheme) -> some View {
        Text(text).font(typography.body(12)).foregroundStyle(theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var serverStatus: String {
        switch metrics.ollama {
        case .loaded, .unloaded: "Онлайн"
        case .offline: "Офлайн"
        case .checking: "Проверка…"
        case .unknown: "Неизвестно"
        }
    }

    private var modelStatus: String {
        switch metrics.ollama {
        case .loaded: "Загружена"
        case .unloaded: "Выгружена"
        case .offline, .unknown: "Неизвестно"
        case .checking: "Проверка…"
        }
    }

    private func gauge(_ name: String, _ text: String, ratio: Double?, samples: [HUDSample], value: KeyPath<HUDSample, Double?>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            row(name, text)
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(0..<16, id: \.self) { index in
                        Rectangle().opacity(ratio.map { Double(index) / 16 < $0 ? 1 : 0.15 } ?? 0.1)
                    }
                }.frame(height: 4).accessibilityLabel("\(name): \(text)")
                HUDSparkline(samples: samples, value: value).frame(width: 52, height: 16)
                    .accessibilityLabel("График \(name) за последнюю минуту")
            }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }.font(InterfaceTypography.shared.body(13))
    }
}

private struct HUDSparkline: View {
    let samples: [HUDSample]
    let value: KeyPath<HUDSample, Double?>

    var body: some View {
        Canvas { context, size in
            guard let end = samples.last?.time else { return }
            var path = Path()
            var lastTime: TimeInterval?
            var drawing = false
            for sample in samples {
                guard let value = sample[keyPath: value], value.isFinite else { drawing = false; continue }
                let point = CGPoint(x: size.width * max(0, (sample.time - (end - 60)) / 60),
                                    y: size.height * (1 - min(1, max(0, value))))
                if !drawing || lastTime.map({ sample.time - $0 > 6 }) == true { path.move(to: point) }
                else { path.addLine(to: point) }
                drawing = true
                lastTime = sample.time
            }
            context.stroke(path, with: .foreground, lineWidth: 1)
        }
    }
}

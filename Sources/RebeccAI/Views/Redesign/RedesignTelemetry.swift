import SwiftUI

struct RedesignTelemetry: View {
    @ObservedObject var services: ToolServices
    @ObservedObject var metrics: MenuMetricsModel
    let close: () -> Void
    let openCenter: () -> Void
    var interactive = true
    private var t: DesignTokens { .current }
    private var hot: Bool { [metrics.cpuRatio,metrics.memoryRatio,metrics.gpuRatio,metrics.diskRatio].compactMap{$0}.contains{$0 >= 0.7} }
    private var accent: Color { t.color(hot ? "color.accent.coral" : "color.accent.teal") }
    var body: some View {
        VStack(spacing:0) {
            WindowHeading(title:"Телеметрия",height:t.rowHeight("telemetry","titleBar"),markRoot:services.characterAssetsURL,close:close)
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    metric("CPU",metrics.cpu,metrics.cpuRatio,\.cpu)
                    metric("RAM",metrics.memory == "—" || metrics.memory == "…" ? metrics.memory : "Занято " + metrics.memory,metrics.memoryRatio,\.memory)
                    metric("GPU",metrics.gpu,metrics.gpuRatio,\.gpu)
                        .help("Общая загрузка GPU Mac, не доля модели")
                    metric("ДИСК",metrics.disk,metrics.diskRatio,\.disk)
                    detail(metrics.modelAttribution,metrics.modelCPU)
                    detail(metrics.modelAttribution == "CPU модели" ? "RAM модели" : "RAM Ollama суммарно",metrics.modelMemory)
                    detail("Тепловой статус",metrics.thermal)
                    detail("Сервис",metrics.serviceText)
                    detail("Модель",metrics.modelText)
                    if !services.quietStatus.isEmpty {
                        Text(services.quietStatus).font(InterfaceTypography.shared.body(11))
                            .foregroundStyle(t.color("color.accent.coral")).padding(8)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(t.color("color.accent.coral").opacity(0.06))
                    }
                    DisclosureGroup("Диагностика") {
                        detail("Ребекка · CPU",metrics.appCPU)
                        detail("Ребекка · RAM",metrics.appMemory)
                        detail("Давление памяти",metrics.memoryPressure)
                        detail("Swap",metrics.swap)
                        Text("Статус сервиса проверен при открытии или вручную; это не непрерывный мониторинг.").font(InterfaceTypography.shared.body(11))
                        Button("Проверить сервис") { if interactive { Task { await metrics.refreshModel(services:services) } } }.buttonStyle(TokenButtonStyle())
                        Text(metrics.modelDetail).font(InterfaceTypography.shared.body(11))
                        Text("CPU, RAM, GPU и диск выше — весь Mac.").font(InterfaceTypography.shared.body(11))
                    }.font(InterfaceTypography.shared.body(11)).tint(accent)
                }.padding(10)
            }.frame(maxHeight:.infinity)
            VStack(spacing:0) {
                Hairline()
                Button(action:openCenter) { Text("ОТКРЫТЬ ЦЕНТР УПРАВЛЕНИЯ").frame(maxWidth:.infinity) }
                    .buttonStyle(TokenButtonStyle(danger:true)).padding(10)
            }.frame(height:t.rowHeight("telemetry","foot"))
        }.foregroundStyle(t.color("color.text.secondary"))
            .panelSurface(fill:t.color("color.surface.thread"),border:hot ? accent : nil)
            .task(id:services.settings?.model.name) { if interactive { await metrics.refreshModel(services:services) } }
            .onChange(of:services.busy) { _, busy in if !busy && interactive { Task { if interactive { await metrics.refreshModel(services:services) } } } }
    }
    private func metric(_ label:String,_ text:String,_ ratio:Double?,_ key:KeyPath<HUDSample,Double?>) -> some View {
        VStack(spacing:3) {
            HStack(alignment:.firstTextBaseline) {
                Text(label).font(InterfaceTypography.shared.body(12,weight:500))
                Spacer(minLength:4)
                Text(known(text)).font(InterfaceTypography.shared.mono(10)).foregroundStyle(accent).multilineTextAlignment(.trailing)
            }
            HStack {
                HStack(spacing:2) {
                    ForEach(0..<20,id:\.self) { i in Rectangle().fill(accent.opacity(ratio.map { Double(i)/20 < $0 ? 1 : 0.14 } ?? 0.1)) }
                }.frame(width:158,height:5)
                Spacer()
                MetricSparkline(samples:metrics.history.samples,key:key).frame(width:42,height:14).foregroundStyle(accent)
            }.accessibilityHidden(true)
        }.frame(minHeight:38).accessibilityElement(children:.combine)
            .accessibilityLabel("\(label) всего Mac: \(known(text))")
    }
    private func detail(_ name:String,_ value:String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:8) {
            Text(name).font(InterfaceTypography.shared.body(11))
            Rectangle().fill(t.color("color.line.hair")).frame(height:1)
            Text(known(value)).font(InterfaceTypography.shared.mono(10)).multilineTextAlignment(.trailing)
                .fixedSize(horizontal:false,vertical:true)
        }.foregroundStyle(t.color("color.text.secondary")).accessibilityElement(children:.combine)
    }
    private func known(_ text:String) -> String { text == "…" || text.isEmpty ? "нет данных" : text }
}

private struct MetricSparkline: View {
    let samples:[HUDSample]
    let key:KeyPath<HUDSample,Double?>
    var body:some View {
        Canvas { context,size in
            let recent = Array(samples.suffix(12))
            for (i,sample) in recent.enumerated() {
                guard let value=sample[keyPath:key],value.isFinite else { continue }
                let height=max(1,size.height*min(1,max(0,value)))
                let rect=CGRect(x:CGFloat(i)*3.4,y:size.height-height,width:2,height:height)
                context.fill(Path(rect),with:.foreground)
            }
        }
    }
}

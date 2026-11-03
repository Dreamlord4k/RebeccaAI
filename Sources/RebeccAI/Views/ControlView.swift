import SwiftUI

struct ControlView: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var tools: ToolServices
    @StateObject private var navigation = ControlNavigation()
    @ObservedObject private var accessibility = InterfaceAccessibility.shared

    var body: some View {
        let theme = InterfaceTheme(palette: tools.characterPalette)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkle").foregroundStyle(theme.stressAccent(tools.stressLevel))
                VStack(alignment: .leading, spacing: 2) {
                    Text("ЦЕНТР УПРАВЛЕНИЯ").font(.system(size: 16, weight: .bold, design: .monospaced))
                    Text("RebeccAI · локальный помощник").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(tools.settings?.model.name ?? "Модель не выбрана")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.telemetry)
                    Text(tools.stressLabel).font(.caption).foregroundStyle(theme.stressAccent(tools.stressLevel))
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(theme.background.opacity(0.98))
            Rectangle().fill(theme.stressAccent(tools.stressLevel).opacity(0.65)).frame(height: 1)
                .overlay(alignment: .leading) {
                    if tools.interfaceGlitch != 0 {
                        Rectangle().fill(theme.secondary.opacity(0.5)).frame(height: 1).offset(x: tools.interfaceGlitch)
                    }
                }
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("РАЗДЕЛЫ").font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.telemetry).padding(.bottom, 7)
                    ForEach(ControlSection.allCases) { section in
                        navigationButton(section, theme: theme)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14).frame(width: 170).frame(maxHeight: .infinity, alignment: .topLeading)
                .background(theme.background.opacity(0.96))
                Rectangle().fill(theme.primary.opacity(0.2)).frame(width: 1)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(navigation.selection.title.uppercased())
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.primary)
                        Spacer()
                        Text("НАСТРОЙКИ / \(navigation.selection.title.uppercased())")
                            .font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.telemetry)
                    }.padding(.horizontal, 18).padding(.top, 16)
                    SettingsForm(model: model, tools: tools, selection: navigation.selection)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        if !model.message.isEmpty {
                            Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        HStack {
                            if model.readOnly {
                                Button("Загрузить заново") { Task { await model.load() } }
                                    .buttonStyle(InterfaceButtonStyle(color: theme.telemetry))
                            }
                            Spacer()
                            Button("Отмена") { model.reset(); model.message = "Изменения отменены." }
                                .buttonStyle(InterfaceButtonStyle(color: theme.primary, enabled: !(model.busy || model.readOnly)))
                                .disabled(model.busy || model.readOnly)
                            Button("Сохранить") { Task { await model.save() } }
                                .buttonStyle(InterfaceButtonStyle(color: theme.secondary, enabled: !(model.busy || model.readOnly)))
                                .keyboardShortcut(.defaultAction)
                                .disabled(model.busy || model.readOnly)
                        }
                    }.padding(16)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                theme.background.opacity(accessibility.reduceTransparency ? 1 : 0.94)
                InterfaceScanlines()
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 660, minHeight: 480)
    }

    private func navigationButton(_ section: ControlSection, theme: InterfaceTheme) -> some View {
        let selected = navigation.selection == section
        return Button { navigation.selection = section } label: {
            HStack(spacing: 8) {
                Image(systemName: section.icon).frame(width: 16)
                Text(section.title).font(.system(size: 12, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .foregroundStyle(selected ? theme.primary : .white.opacity(0.8))
            .background(selected ? theme.primary.opacity(0.12) : .clear, in: CutCornerShape(cut: 5))
            .overlay(CutCornerShape(cut: 5).stroke(selected ? theme.primary.opacity(0.65) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(section.title)
    }
}

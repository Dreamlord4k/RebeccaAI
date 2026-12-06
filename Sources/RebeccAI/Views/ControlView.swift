import SwiftUI

struct ControlView: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var tools: ToolServices
    var chat: ChatViewModel?
    var close:()->Void
    var minimize:()->Void
    @StateObject private var navigation = ControlNavigation()
    @ObservedObject private var accessibility = InterfaceAccessibility.shared

    init(model:SettingsViewModel,tools:ToolServices,chat:ChatViewModel? = nil,navigation:ControlNavigation? = nil,close:@escaping ()->Void = {},minimize:@escaping ()->Void = {}) {
        self.model=model; self.tools=tools; self.chat=chat; self.close=close; self.minimize=minimize
        _navigation=StateObject(wrappedValue:navigation ?? ControlNavigation())
    }
    var body:some View {
        if Redesign.enabled {
            RedesignControlView(model:model,tools:tools,chat:chat,navigation:navigation,close:close,minimize:minimize)
        } else { legacy }
    }
    @ViewBuilder private var legacy: some View {
        let theme = InterfaceTheme(palette: tools.characterPalette)
        let typography = InterfaceTypography.shared
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Центр управления").font(typography.display(18))
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(theme.background.opacity(0.98))
            Rectangle().fill(theme.primary.opacity(0.18)).frame(height: 1)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(ControlSection.allCases.filter { $0 != .chats || chat != nil }) { section in
                        navigationButton(section, theme: theme)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14).frame(width: 170).frame(maxHeight: .infinity, alignment: .topLeading)
                .background(theme.background.opacity(0.96).overlay(.white.opacity(0.025)))
                Rectangle().fill(theme.primary.opacity(0.12)).frame(width: 1)
                VStack(alignment: .leading, spacing: 0) {
                    if navigation.selection == .memory {
                        MemoryManagementView(tools: tools)
                    } else if navigation.selection == .chats, let chat {
                        ConversationListView(chat: chat, theme: theme)
                    } else {
                    SettingsForm(model: model, tools: tools, selection: navigation.selection)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        if !model.message.isEmpty {
                            Text(model.message).font(typography.body(13)).foregroundStyle(theme.secondaryText)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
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
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .font(typography.body(14))
        .foregroundStyle(theme.text)
        .tint(theme.primary)
        .background {
            ZStack {
                theme.background.opacity(accessibility.reduceTransparency ? 1 : 0.94)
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
                Text(section.title).font(InterfaceTypography.shared.body(14, weight: selected ? 500 : 400))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .foregroundStyle(selected ? theme.primary : theme.secondaryText)
            .background(selected ? theme.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(section.title)
    }
}

import AppKit
import RebeccAICore
import SwiftUI

private final class MenuConfirmation: ObservableObject { @Published var clear = false }

struct RedesignMenuPanel: View {
    @ObservedObject var services: ToolServices
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var windows: ChatWindowState
    @ObservedObject var memory: MemoryManagementModel
    let close: () -> Void
    let openSection: (ControlSection) -> Void
    var interactive = true
    @StateObject private var confirmation = MenuConfirmation()
    private var t: DesignTokens { .current }
    var body: some View {
        VStack(spacing: 0) {
            WindowHeading(title: services.characterDisplayName ?? "Ассистент", height: t.rowHeight("menu","titleBar"), markRoot: services.characterAssetsURL, close: close)
            HStack {
                Text(memory.busy ? "ПАМЯТЬ  проверяется" : memory.hasLoaded && memory.error.isEmpty ? "ПАМЯТЬ  \(memory.entries.count) записей" : "ПАМЯТЬ  нет данных")
                Spacer()
            }.font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.legibleDim(over:t.color("color.surface.statusStrip")))
                .padding(.horizontal,10).frame(height:t.rowHeight("menu","statusStrip"))
                .background(t.color("color.surface.foot"))
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    section("ДЕЙСТВИЯ")
                    row("Новый", icon: "plus") { chat.newChat(); close() }.disabled(chat.busy)
                    row("История", icon: "clock.arrow.circlepath") { windows.showHistory?(); close() }
                    row("Очистить", icon: "eraser", detail: chat.lines.isEmpty ? "пусто" : nil) { confirmation.clear = true }
                        .disabled(chat.lines.isEmpty || chat.busy)
                    section("НАСТРОЙКИ").padding(.top,8)
                    HStack {
                        Button { openSection(.memory) } label: { Label("Память",systemImage:"brain.head.profile").frame(maxWidth:.infinity,alignment:.leading) }
                            .buttonStyle(.plain)
                        Toggle("Память", isOn: Binding(get:{ memory.enabled }, set: { value in
                            if interactive { Task { await memory.perform(.setEnabled(value,revision:memory.revision)) } }
                        })).labelsHidden().tint(t.color("color.accent.teal")).toggleStyle(.switch).controlSize(.mini)
                            .disabled(memory.busy || !memory.hasLoaded || !memory.error.isEmpty).accessibilityLabel("Локальная память")
                    }.padding(.horizontal,8).frame(minHeight:32)
                    row("Модель", icon:"cpu",detail:services.settings?.model.name ?? "не выбрана") { openSection(.model) }
                    row("Настройки",icon:"gearshape") { openSection(.character) }
                    if !memory.error.isEmpty { Text(memory.error).font(InterfaceTypography.shared.body(11)).foregroundStyle(t.color("color.accent.coral")).padding(8) }
                }.padding(8)
            }
            VStack(spacing:4) {
                Hairline()
                row("Выход",icon:"power") { if interactive { NSApp.terminate(nil) } }
                    .foregroundStyle(t.color("color.accent.coral"))
                Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "ЛОКАЛЬНАЯ СБОРКА")
                    .font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.color("color.text.dim"))
            }.padding(.horizontal,8).padding(.bottom,8)
        }.font(InterfaceTypography.shared.body(12,weight:500)).foregroundStyle(t.color("color.text.secondary"))
            .panelSurface(fill:t.color("color.surface.thread"))
            .task { if interactive { await memory.load() } }
            .alert("Очистить контекст текущего чата?", isPresented:$confirmation.clear) {
                Button("Очистить",role:.destructive) { if interactive { chat.newChat(); close() } }
                Button("Отмена",role:.cancel) {}
            } message: { Text("Откроется пустой чат. Сохранённая история и локальная память останутся.") }
            .onExitCommand(perform:close)
    }
    private func section(_ title:String) -> some View {
        HStack(spacing:8) { Text(title).tracking(1.6); Hairline() }
            .font(InterfaceTypography.shared.mono(10)).foregroundStyle(t.color("color.text.dim")).padding(.vertical,8).padding(.horizontal,4)
    }
    private func row(_ title:String,icon:String,detail:String? = nil, action:@escaping ()->Void) -> some View {
        Button { if interactive { action() } } label: {
            HStack(spacing:10) {
                Image(systemName:icon).frame(width:12)
                Text(title)
                Spacer(minLength:4)
                if let detail { Text(detail).font(InterfaceTypography.shared.mono(10)).lineLimit(1).truncationMode(.middle).foregroundStyle(t.color("color.text.dim")) }
            }.padding(.horizontal,8).frame(minHeight:32).contentShape(Rectangle()).modifier(TokenFocusOutline())
        }.buttonStyle(.plain)
    }
}

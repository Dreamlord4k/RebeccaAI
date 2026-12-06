import AppKit
import SwiftUI

struct RedesignControlView: View {
    @ObservedObject var model:SettingsViewModel
    @ObservedObject var tools:ToolServices
    var chat:ChatViewModel?
    @ObservedObject var navigation:ControlNavigation
    let close:()->Void
    let minimize:()->Void
    var interactive=true
    @StateObject private var history=HistoryPresentation()
    private var t:DesignTokens { .current }
    private var directPage:Bool { [.memory,.chats].contains(navigation.selection) }
    var body:some View {
        GeometryReader { geometry in
            VStack(spacing:0) {
                header
                HStack(spacing:0) {
                    ScrollView {
                        VStack(spacing:1) {
                            ForEach(ControlSection.allCases.filter { $0 != .chats || chat != nil }) { section in
                                navItem(section)
                            }
                        }.padding(.horizontal,10).padding(.top,10)
                    }.frame(width:min(236,geometry.size.width*0.3))
                        .background(t.color("color.surface.sidebar"))
                    VStack(spacing:0) {
                        pageTitle
                        if !model.message.isEmpty {
                            Text(model.message).font(InterfaceTypography.shared.body(12))
                                .foregroundStyle(t.color(model.errors.isEmpty ? "color.text.secondary" : "color.accent.coral"))
                                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true).padding(.horizontal,24).padding(.bottom,8)
                        }
                        page.frame(maxWidth:.infinity,maxHeight:.infinity)
                        footer
                    }.background(t.color("color.surface.thread"))
                }
            }.panelSurface()
        }.font(InterfaceTypography.shared.body(12)).toggleStyle(SettingsToggleStyle()).tint(t.color("color.accent.teal")).foregroundStyle(t.color("color.text.primary"))
    }
    private var header:some View {
        HStack(spacing:8) {
            Button(action:close) { Image(systemName:"xmark").frame(width:24,height:28) }.accessibilityLabel("Закрыть центр управления")
            Button(action:minimize) { Image(systemName:"minus").frame(width:24,height:28) }.accessibilityLabel("Свернуть центр управления")
            HStack(spacing:8) {
                PixelMark(directory:tools.characterAssetsURL,size:14)
                Text("ЦЕНТР УПРАВЛЕНИЯ").font(InterfaceTypography.shared.mono(10.5,weight:500)).tracking(2.6)
                Spacer(minLength:0)
            }.overlay(NativeWindowDragArea())
        }.buttonStyle(.plain).padding(.horizontal,10).frame(height:t.rowHeight("controlCenter","titleBar"))
            .background(t.color("color.surface.statusStrip"))
    }
    private var pageTitle:some View {
        HStack {
            Text(navigation.selection == .model ? "ЛОКАЛЬНАЯ МОДЕЛЬ" : navigation.selection.title.uppercased())
                .font(InterfaceTypography.shared.body(20,weight:700)).italic().tracking(1.2)
            Spacer(minLength:0)
        }.foregroundStyle(t.color("color.accent.teal")).padding(.horizontal,24).padding(.top,16).padding(.bottom,12)
    }
    @ViewBuilder private var page:some View {
        if navigation.selection == .memory {
            MemoryManagementView(tools:tools)
        } else if navigation.selection == .chats,let chat {
            RedesignHistory(chat:chat,state:history,interactive:interactive)
        } else { SettingsForm(model:model,tools:tools,selection:navigation.selection) }
    }
    private var footer:some View {
        HStack(spacing:8) {
            if directPage {
                Text("Изменения применяются сразу").font(InterfaceTypography.shared.body(11)).foregroundStyle(t.legibleDim(over:t.color("color.surface.statusStrip")))
            } else if model.readOnly {
                Button("Загрузить заново") { if interactive { Task { await model.load() } } }.buttonStyle(TokenButtonStyle()).disabled(model.busy)
            }
            Spacer(minLength:0)
            Button("Отмена") { if interactive { model.reset(); model.message="Изменения отменены." } }
                .buttonStyle(TokenButtonStyle(neutral:true)).disabled(directPage || model.busy || model.readOnly)
            Button("Сохранить") { if interactive { Task { await model.save() } } }
                .buttonStyle(TokenButtonStyle(primary:true,danger:true)).keyboardShortcut(.defaultAction)
                .disabled(directPage || model.busy || model.readOnly)
        }.padding(.horizontal,24).frame(height:t.rowHeight("controlCenter","foot"))
            .background(t.color("color.surface.statusStrip")).overlay(alignment:.top) { Hairline() }
    }
    private func navItem(_ section:ControlSection) -> some View {
        let selected=section == navigation.selection
        return Button { navigation.selection=section } label: {
            HStack(spacing:10) { Image(systemName:section.icon).frame(width:14); Text(section.title); Spacer(minLength:0) }
                .font(InterfaceTypography.shared.body(12,weight:selected ? 500 : 400))
                .foregroundStyle(t.color(selected ? "color.text.primary" : "color.text.secondary"))
                .padding(.horizontal,10).frame(height:32).contentShape(Rectangle()).modifier(TokenFocusOutline())
                .background(selected ? t.color("color.surface.raised") : .clear)
                .overlay(alignment:.leading) { if selected { Rectangle().fill(t.color("color.accent.coral")).frame(width:2).padding(.vertical,4) } }
        }.buttonStyle(.plain).accessibilityLabel(section.title).accessibilityValue(selected ? "Выбрано" : "")
    }
}

struct NativeWindowDragArea:NSViewRepresentable {
    func makeNSView(context:Context)->NSView { DragArea() }
    func updateNSView(_ nsView:NSView,context:Context) {}
    private final class DragArea:NSView {
        override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
        override func mouseDown(with event:NSEvent) { window?.performDrag(with:event) }
        override func isAccessibilityElement()->Bool { false }
    }
}

import SwiftUI
import RebeccAICore

struct SettingsSection<Content:View>: View {
    let title:String
    @ViewBuilder let content:Content
    var body:some View {
        if Redesign.enabled { content }
        else { Section(header:Text(title).font(InterfaceTypography.shared.header(16)).foregroundStyle(InterfaceTheme(palette:nil).primary)) { content } }
    }
}

/// Keep a persistent visible label when the field moves out of native Form.
struct SettingsTextField: View {
    let title:String
    @Binding var text:String
    init(_ title:String,text:Binding<String>) { self.title=title; _text=text }
    var body:some View {
        if Redesign.enabled {
            HStack(alignment:.firstTextBaseline,spacing:12) {
                Text(title).font(InterfaceTypography.shared.body(12)).fixedSize(horizontal:false,vertical:true)
                    .foregroundStyle(DesignTokens.current.color("color.text.primary"))
                Spacer(minLength:0)
                TextField("",text:$text,prompt:Text("—")).labelsHidden().textFieldStyle(.plain)
                    .font(InterfaceTypography.shared.mono(11)).multilineTextAlignment(.trailing)
                    .frame(minWidth:50,maxWidth:220).accessibilityLabel(title)
            }.frame(minHeight:32)
        } else { TextField(title,text:$text) }
    }
}

struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration:Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing:16) {
                configuration.label.font(InterfaceTypography.shared.body(12)).multilineTextAlignment(.leading)
                Spacer(minLength:4)
                ZStack(alignment:configuration.isOn ? .leading : .trailing) {
                    Rectangle().fill(DesignTokens.current.color(configuration.isOn ? "color.accent.teal" : "color.line.strong"))
                    Rectangle().fill(DesignTokens.current.color(configuration.isOn ? "color.surface.thread" : "color.text.muted")).frame(width:14,height:14).padding(2)
                }.frame(width:34,height:18).accessibilityHidden(true)
            }.frame(minHeight:32).contentShape(Rectangle()).modifier(TokenFocusOutline())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "Включено" : "Выключено")
    }
}

struct SettingsButtonStyle:ButtonStyle {
    let color:Color
    @ViewBuilder func makeBody(configuration:Configuration)->some View {
        if Redesign.enabled { TokenButtonStyle(neutral:true).makeBody(configuration:configuration) }
        else { InterfaceButtonStyle(color:color).makeBody(configuration:configuration) }
    }
}

struct SettingsThinkingPicker:View {
    @Binding var selection:ThinkingMode
    var body:some View {
        HStack {
            Text("Мышление").font(InterfaceTypography.shared.body(12))
            Spacer(minLength:4)
            HStack(spacing:1) {
                ForEach([ThinkingMode.auto,.never,.always],id:\.self) { mode in
                    Button { selection=mode } label: { Text(mode.title).frame(maxWidth:.infinity) }
                        .buttonStyle(TokenButtonStyle(neutral:mode != selection))
                        .accessibilityLabel("Мышление: \(mode.title)")
                        .accessibilityValue(mode == selection ? "Выбрано" : "")
                }
            }.frame(maxWidth:270)
        }.frame(minHeight:32)
    }
}

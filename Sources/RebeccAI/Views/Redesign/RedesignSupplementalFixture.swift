import RebeccAICore
import SwiftUI

struct RedesignSupplementalFixture:View {
    let fixture:RedesignFixture
    let markRoot:URL?
    var body:some View {
        Group {
            switch fixture {
            case .approval,.approvalLong:
                ApprovalView(request:Self.request(long:fixture == .approvalLong),allow:{},cancel:{})
            case .reminder:
                ThoughtFixture(text:"Пора вернуться к ревью PR.",title:"Напоминание",markRoot:markRoot,actions:[.done,.snooze,.dismiss])
            case .thought:
                VStack(alignment:.leading,spacing:24) {
                    Text("ОБЛАЧКО МЫСЛЕЙ").font(InterfaceTypography.shared.mono(12)).tracking(2.6)
                    HStack(alignment:.top,spacing:26) {
                        ThoughtFixture(text:"Тишина — тоже неплохо. Но я наготове.",markRoot:markRoot).frame(width:232)
                        ThoughtFixture(text:"Ты давно не заглядывал.",markRoot:markRoot).frame(width:232)
                        ThoughtFixture(text:"Думаю, что тут важнее — сроки или порядок.",markRoot:markRoot).frame(width:232)
                    }
                    Text("Нативные экземпляры; таймер и захват данных здесь не запускаются.")
                        .font(InterfaceTypography.shared.mono(10)).foregroundStyle(DesignTokens.current.color("color.text.secondary"))
                    Spacer(minLength:0)
                }.padding(24)
            case .formats:
                HStack(alignment:.top,spacing:24) {
                    VStack(alignment:.leading,spacing:14) {
                        Text("ФОРМАТЫ ТЕКСТА").font(InterfaceTypography.shared.mono(12)).tracking(2.6)
                        ForEach([400,500,600,700],id:\.self) { weight in Text("Кириллица · Ёё № — °").font(InterfaceTypography.shared.body(15,weight:CGFloat(weight))) }
                        ForEach([11,12,13,14,16,20,28],id:\.self) { size in Text("Собери утренний бриф").font(InterfaceTypography.shared.body(CGFloat(size),weight:600)) }
                    }.frame(width:390)
                    ChatMessageView(source:"Обычный текст реплики. **Важное — полужирным.**\n\n*Уточнение — курсивом.*\n\nФайл `daily_note.md` за вчера.\n\n- Бриф — до 18:00\n- Ревью PR — перенесено\n\n> Тишина — тоже неплохо.\n\n| Задача | Статус |\n| --- | --- |\n| Бриф | В работе |\n\n```swift\nlet command = \"показать бриф\"\n```",theme:InterfaceTheme(palette:nil),openLink:{_ in})
                        .frame(maxWidth:.infinity,alignment:.leading)
                }.padding(24)
            default: EmptyView()
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .foregroundStyle(DesignTokens.current.color("color.text.primary"))
            .background(DesignTokens.current.color("color.surface.thread"))
    }
    static func request(long:Bool=false)->ApprovalRequest {
        let command=long ? String(repeating:"printf '%s\\n' 'Проверка длинной команды'; ",count:35) : "printf '%s\\n' 'Проверка'"
        return ApprovalRequest(id:UUID(),name:"run_shell",risk:.shell,
            arguments:["command":.string(command),"explanation":.string("Вывести тестовую строку; это статическая фикстура, команда не запускается.")],
            preview:"Выполнить команду",source:.llm,resultOrigins:[ToolResultOrigin(tool:"read_text",target:"/tmp/gallery-input.txt")])
    }
}

private struct ThoughtFixture:View {
    @StateObject private var model:SpeechBubbleModel
    init(text:String,title:String="",markRoot:URL?,actions:[SpeechBubbleAction]=[]) {
        let model=SpeechBubbleModel();model.text=text;model.title=title;model.markRoot=markRoot;model.actions=actions
        _model=StateObject(wrappedValue:model)
    }
    var body:some View { RedesignThoughtBubble(model:model,open:{},action:{_ in}) }
}

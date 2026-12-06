import AppKit
import SwiftUI

struct RedesignThoughtBubble:View {
    @ObservedObject var model:SpeechBubbleModel
    let open:()->Void
    let action:(SpeechBubbleAction)->Void
    private var t:DesignTokens { .current }
    var body:some View {
        Group {
            if model.actions.isEmpty {
                Button { if model.canOpen { open() } } label: { content }.buttonStyle(.plain)
            } else { content }
        }
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                PixelMark(directory:model.markRoot,state:model.busy ? .thinking : .idle,size:8)
                Text(model.title.isEmpty ? "МЫСЛЬ" : model.title.uppercased())
                    .font(InterfaceTypography.shared.mono(10)).tracking(1.6)
            }.foregroundStyle(t.color("color.accent.teal-mint"))
            Text(model.text.isEmpty ? " " : model.text)
                .font(InterfaceTypography.shared.body(15,weight:600)).lineSpacing(3.75)
                .foregroundStyle(t.color("color.text.message"))
                .lineLimit(model.isTranslation ? 5 : 4).multilineTextAlignment(.leading)
                .fixedSize(horizontal:false,vertical:true)
                .onTapGesture { if !model.actions.isEmpty && model.canOpen { open() } }
            if !model.detail.isEmpty {
                Text(model.detail).font(InterfaceTypography.shared.body(11))
                    .foregroundStyle(t.color("color.text.secondary")).lineLimit(2)
            }
            if !model.actions.isEmpty {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:6) { actions }
                    VStack(alignment:.leading,spacing:6) { actions }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).padding(.bottom,6)
            .background(ThoughtBubbleShape().fill(t.color("color.surface.raised")))
            .overlay(ThoughtBubbleShape().stroke(t.color("color.line.strong"),lineWidth:1))
            .contentShape(ThoughtBubbleShape())
            .accessibilityElement(children:.contain)
            .accessibilityLabel(model.isTranslation ? "Перевод" : "Реплика ассистента")
            .accessibilityAction(named:Text("Открыть в чате")) { if model.canOpen { open() } }
    }
    private var actions:some View {
        ForEach(model.actions,id:\.rawValue) { item in
            Button(item.title) { action(item) }.buttonStyle(TokenButtonStyle(neutral:true))
                .accessibilityLabel(item == .acknowledge ? "Подтвердить прочтение" : item.title)
        }
    }
}

struct ThoughtBubbleShape:Shape {
    func path(in r:CGRect)->Path {
        let c=min(10,r.width/4,r.height/4), b=r.maxY-6
        var p=Path();p.move(to:.zero)
        for q in [CGPoint(x:r.maxX-c,y:0),CGPoint(x:r.maxX,y:c),CGPoint(x:r.maxX,y:b),
                  CGPoint(x:r.maxX-12,y:b),CGPoint(x:r.maxX-9,y:b+2),CGPoint(x:r.maxX-6,y:b+2),
                  CGPoint(x:r.maxX-6,y:b+4),CGPoint(x:r.maxX-3,y:b+4),CGPoint(x:r.maxX-3,y:r.maxY),
                  CGPoint(x:r.maxX-16,y:b),CGPoint(x:c,y:b),CGPoint(x:0,y:b-c)] { p.addLine(to:q) }
        p.closeSubpath();return p
    }
}

@MainActor
enum RedesignBubbleLayout {
    static func size(for content:SpeechBubbleContent)->CGSize {
        let width:CGFloat=content.isTranslation || !content.actions.isEmpty ? max(280,content.size.width) : 232
        let paragraph=NSMutableParagraphStyle();paragraph.lineSpacing=3.75
        let font=InterfaceTypography.shared.nsFont(15,weight:600)
        let measured=(content.text as NSString).boundingRect(with:CGSize(width:width-24,height:1000),
            options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font,.paragraphStyle:paragraph])
        let textHeight=min(CGFloat(content.isTranslation ? 5 : 4)*23,ceil(measured.height))
        let extra:CGFloat=(content.detail.isEmpty ? 0 : 36)+(content.actions.isEmpty ? 0 : 70)
        return CGSize(width:width,height:max(content.isTranslation || !content.actions.isEmpty ? content.size.height : 0,textHeight+54+extra))
    }
}

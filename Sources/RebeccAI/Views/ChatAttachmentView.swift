import AppKit
import RebeccAICore
import SwiftUI

struct ChatAttachmentStrip: View {
    @ObservedObject var chat: ChatViewModel
    let theme: InterfaceTheme

    var body: some View {
        let typography = InterfaceTypography.shared
        VStack(alignment: .leading, spacing: 5) {
            if chat.attachmentBusy {
                HStack(spacing: 6) {
                    if Redesign.enabled { PixelMark(state: .busy, size: 14) }
                    else { ProgressView().controlSize(.small).tint(theme.primary) }
                    Text("Обрабатываю вложение…").font(typography.body(13)).foregroundStyle(theme.secondaryText)
                    Button("Отмена") { chat.cancelAttachmentProcessing() }
                        .buttonStyle(.plain).font(typography.body(12))
                }
            }
            if !chat.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(chat.attachments) { attachment in
                            ChatAttachmentChip(attachment: attachment, theme: theme) {
                                chat.removeAttachment(attachment.id)
                            }
                        }
                    }
                }
            }
            if let error = chat.attachmentError, !error.isEmpty {
                Text(error).font(typography.body(12)).foregroundStyle(theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ChatAttachmentChip: View {
    let attachment: ChatAttachment
    let theme: InterfaceTheme
    let remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            preview
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.displayName).font(InterfaceTypography.shared.body(12)).lineLimit(1)
                Text(byteText).font(InterfaceTypography.shared.body(11)).foregroundStyle(theme.disabledText)
            }
            if let remove {
                Button(action: remove) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Удалить вложение \(attachment.displayName)")
            }
        }
        .padding(4)
        .background(theme.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
    }

    @ViewBuilder private var preview: some View {
        if attachment.kind == .image, let data = attachment.data, let thumbnail = NSImage(data: data) {
            Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: attachment.kind == .audio ? "waveform" : "doc.text")
                .resizable().scaledToFit().padding(4).foregroundStyle(theme.primary)
        }
    }

    private var byteText: String {
        ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file)
    }
}

struct ChatAttachmentBadges: View {
    let attachments: [ChatAttachment]
    let theme: InterfaceTheme

    var body: some View {
        if !attachments.isEmpty {
            HStack(spacing: 4) {
                ForEach(attachments) { attachment in
                    ChatAttachmentChip(attachment: attachment, theme: theme, remove: nil)
                }
            }
        }
    }
}

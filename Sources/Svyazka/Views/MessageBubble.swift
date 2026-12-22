import SwiftUI
import SvyazkaCore

struct MessageBubble: View {
    let model: AppModel
    let message: Message
    let quoted: Message?
    let showAuthor: Bool
    let openFile: () -> Void
    @Environment(\.colorScheme) var colorScheme

    private var settings: SvyazkaCore.Settings { model.data.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showAuthor {
                Text(model.data.senderName(message.senderId))
                    .font(.caption).bold()
                    .foregroundStyle(Theme.accents[Format.colorIndex(message.senderId, count: Theme.accents.count)])
            }
            if let origin = message.forwardedFrom {
                Text("Переслано от " + origin).font(.caption).italic()
            }
            if let quoted {
                HStack(spacing: 6) {
                    Rectangle().fill(Theme.accent(settings)).frame(width: 3, height: 30)
                    VStack(alignment: .leading) {
                        Text(model.data.senderName(quoted.senderId)).font(.caption).bold()
                        Text(quoted.preview).font(.caption).lineLimit(1)
                    }
                }
            }
            if let attachment = message.attachment {
                Button(action: openFile) { attachmentView(attachment) }
                    .buttonStyle(.plain)
            }
            if !message.text.isEmpty {
                Text(message.text).font(.system(size: settings.textSize))
            }
            HStack(spacing: 4) {
                if let reaction = message.reaction { Text(reaction) }
                if message.isEdited { Text("изменено") }
                Text(Format.time(message.date))
                if message.isOutgoing { Text(statusMark) }
            }
            .font(.caption2)
            .foregroundStyle(message.status == .failed ? Color.red : Color.secondary)
        }
        .padding(10)
        .background(Theme.bubble(outgoing: message.isOutgoing, dark: colorScheme == .dark))
        .clipShape(RoundedRectangle(cornerRadius: settings.bubbleRadius))
    }

    private var statusMark: String {
        switch message.status {
        case .sending: return "🕓"
        case .sent: return "✓"
        case .read: return "✓✓"
        case .failed: return "не отправлено"
        }
    }

    @ViewBuilder private func attachmentView(_ attachment: Attachment) -> some View {
        if attachment.isImage {
            AsyncImage(url: model.storage.url(for: attachment)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ProgressView()
            }
            .frame(width: 220, height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").font(.title)
                    .foregroundStyle(Theme.accent(settings))
                VStack(alignment: .leading) {
                    Text(attachment.fileName).lineLimit(2)
                    Text(Format.size(attachment.size)).font(.caption).foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

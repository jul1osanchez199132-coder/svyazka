import SwiftUI
import SkipKit
import SvyazkaCore

struct ChatView: View {
    let model: AppModel
    let chatId: String

    @State var text = ""
    @State var replyTo: Message?
    @State var editing: Message?
    @State var forwarding: Message?
    @State var searching = false
    @State var query = ""
    @State var confirmClear = false
    @State var jumpTo: String?

    @State var pickFile = false
    @State var pickedURL: URL?
    @State var pickedName: String?
    @State var pickedType: String?
    @State var pending: Attachment?

    @State var previewFile = false
    @State var exportFile = false
    @State var openedFile: Attachment?

    @Environment(\.colorScheme) var colorScheme

    private var chat: Chat? { model.data.chat(chatId) }
    private var messages: [Message] {
        let all = chat?.messages ?? []
        if !searching || query.isEmpty { return all }
        return all.filter {
            $0.text.localizedCaseInsensitiveContains(query)
                || ($0.attachment?.fileName.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var title: String { chat?.title ?? model.data.contact(chatId)?.name ?? "Чат" }

    private var subtitle: String {
        if model.typing.contains(chatId) { return "печатает…" }
        if chat?.kind == .group { return "участников: \((chat?.memberIds.count ?? 0) + 1)" }
        if let contact = model.data.contact(chatId) {
            if contact.isOnline { return "в сети" }
            return "был(а) " + Format.listDate(contact.lastSeen)
        }
        return "личное хранилище"
    }

    // Split into stages: one long modifier chain is too slow for the Swift type checker.
    var body: some View {
        withFiles(withDialogs(screen))
    }

    private var screen: some View {
        VStack(spacing: 0) {
            header
            messageList
            composer
        }
        .background(Theme.wallpaper(model.data.settings.wallpaper, dark: colorScheme == .dark))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { chatMenu }
        }
    }

    private var chatMenu: some View {
        Menu {
            Button(searching ? "Закрыть поиск" : "Поиск в чате") {
                searching.toggle()
                query = ""
            }
            if chat != nil {
                Button(chat?.isMuted == true ? "Включить звук" : "Без звука") {
                    model.change { $0.toggleMute(chatId) }
                }
                Button("Очистить историю", role: .destructive) { confirmClear = true }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    private func withDialogs<V: View>(_ content: V) -> some View {
        content
            .onAppear {
                model.opened(chatId)
                if text.isEmpty { text = chat?.draft ?? "" }
            }
            // While editing, the field holds the old message, which is not a draft.
            .onDisappear { model.closed(chatId, draft: editing == nil ? text : "") }
            // Replies that arrive while the chat is on screen are already read.
            .onChange(of: chat?.unread ?? 0) { _, unread in
                if unread > 0 && model.openChatId == chatId { model.change { $0.markRead(chatId) } }
            }
            .confirmationDialog("Очистить историю?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Очистить", role: .destructive) { model.change { $0.clearHistory(chatId) } }
            }
            .sheet(isPresented: forwardingShown) {
                ForwardView(model: model) { target in
                    if let message = forwarding { model.forward(message, to: target) }
                    forwarding = nil
                }
            }
    }

    private var forwardingShown: Binding<Bool> {
        Binding(get: { forwarding != nil }, set: { if !$0 { forwarding = nil } })
    }

    private func withFiles<V: View>(_ content: V) -> some View {
        content
            .withDocumentPicker(isPresented: $pickFile, allowedContentTypes: [UTType.item],
                                selectedDocumentURL: $pickedURL, selectedFilename: $pickedName,
                                selectedFileMimeType: $pickedType)
            .onChange(of: pickedURL) { _, url in
                guard let url else { return }
                pending = model.importFile(url, name: pickedName, mimeType: pickedType)
                pickedURL = nil
            }
            .withDocumentPreview(isPresented: $previewFile, documentURL: fileURL(openedFile),
                                 filename: openedFile?.fileName, type: openedFile?.mimeType)
            .withDocumentExporter(isPresented: $exportFile, contentType: UTType.item,
                                  documentURL: fileURL(openedFile))
    }

    private func fileURL(_ attachment: Attachment?) -> URL? {
        guard let attachment else { return nil }
        return model.storage.url(for: attachment)
    }

    @ViewBuilder private var header: some View {
        Text(subtitle)
            .font(.caption)
            .foregroundStyle(Color.secondary)
            .padding(.vertical, 2)
        if searching {
            TextField("Поиск в чате", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
        }
        if let pinned = chat?.message(chat?.pinnedMessageId) {
            HStack {
                Button {
                    jumpTo = pinned.id
                } label: {
                    VStack(alignment: .leading) {
                        Text("Закреплённое").font(.caption).bold()
                        Text(pinned.preview).font(.caption).lineLimit(1)
                    }
                }
                Spacer()
                Button {
                    model.change { $0.togglePinMessage(chatId, messageId: pinned.id) }
                } label: {
                    Image(systemName: "xmark")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                let dayStarts = firstOfDay(messages)
                LazyVStack(spacing: 6) {
                    ForEach(messages) { message in
                        VStack(spacing: 6) {
                            if dayStarts.contains(message.id) {
                                Text(Format.day(message.date))
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .background(Color.gray.opacity(0.25))
                                    .clipShape(Capsule())
                            }
                            row(message)
                        }
                        .id(message.id)
                    }
                }
                .padding(8)
            }
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: chat?.lastMessage?.id) { _, _ in scrollToEnd(proxy) }
            .onChange(of: jumpTo) { _, id in
                guard let id else { return }
                proxy.scrollTo(id, anchor: .center)
                jumpTo = nil
            }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        if let id = chat?.lastMessage?.id { proxy.scrollTo(id, anchor: .bottom) }
    }

    private func firstOfDay(_ list: [Message]) -> Set<String> {
        var result: Set<String> = []
        var previous: Date?
        for message in list {
            if previous == nil || !Calendar.current.isDate(previous!, inSameDayAs: message.date) {
                result.insert(message.id)
            }
            previous = message.date
        }
        return result
    }

    private func row(_ message: Message) -> some View {
        HStack {
            if message.isOutgoing { Spacer(minLength: 40) }
            MessageBubble(model: model, message: message,
                          quoted: chat?.message(message.replyToId),
                          showAuthor: chat?.kind == .group && !message.isOutgoing) {
                openedFile = message.attachment
                previewFile = true
            }
            .contextMenu { actions(message) }
            if !message.isOutgoing { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder private func actions(_ message: Message) -> some View {
        Button("Ответить") {
            if editing != nil { text = "" }
            editing = nil
            replyTo = message
        }
        ForEach(["👍", "❤️", "😂"], id: \.self) { emoji in
            Button("Реакция \(emoji)") { model.change { $0.react(chatId, messageId: message.id, emoji: emoji) } }
        }
        if !message.text.isEmpty {
            Button("Копировать") { UIPasteboard.general.string = message.text }
        }
        Button("Переслать") { forwarding = message }
        Button(chat?.pinnedMessageId == message.id ? "Открепить" : "Закрепить") {
            model.change { $0.togglePinMessage(chatId, messageId: message.id) }
        }
        if message.attachment != nil {
            Button("Сохранить файл") {
                openedFile = message.attachment
                exportFile = true
            }
        }
        if message.isOutgoing && message.forwardedFrom == nil {
            Button("Изменить") {
                replyTo = nil
                pending = nil
                editing = message
                text = message.text
            }
        }
        if message.status == .failed {
            Button("Отправить ещё раз") {
                model.change { $0.retry(chatId, messageId: message.id) }
                Task { await model.syncNow() }
            }
        }
        Button("Удалить", role: .destructive) {
            if editing?.id == message.id { editing = nil; text = "" }
            if replyTo?.id == message.id { replyTo = nil }
            model.change { $0.delete(chatId, messageId: message.id) }
            Task { await model.syncNow() }
        }
    }

    private var composer: some View {
        VStack(spacing: 4) {
            if let editing {
                banner("Редактирование", editing.preview) {
                    self.editing = nil
                    text = ""
                }
            } else if let replyTo {
                banner("Ответ: " + model.data.senderName(replyTo.senderId), replyTo.preview) { self.replyTo = nil }
            }
            if let pending {
                banner("Файл (\(Format.size(pending.size)))", pending.fileName) { self.pending = nil }
            }
            HStack(spacing: 8) {
                Button {
                    pickFile = true
                } label: {
                    Image(systemName: "plus.circle").font(.title2)
                }
                .disabled(editing != nil)
                TextField("Сообщение", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(5)
                    .onSubmit { if model.data.settings.sendByReturn { submit() } }
                Button {
                    submit()
                } label: {
                    Image(systemName: editing == nil ? "paperplane.fill" : "checkmark.circle.fill").font(.title2)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pending == nil)
            }
        }
        .padding(8)
        .background(Theme.bubble(outgoing: false, dark: colorScheme == .dark))
    }

    private func banner(_ title: String, _ detail: String, close: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title).font(.caption).bold().foregroundStyle(Theme.accent(model.data.settings))
                Text(detail).font(.caption).lineLimit(1)
            }
            Spacer()
            Button(action: close) { Image(systemName: "xmark") }
        }
    }

    private func submit() {
        if let message = editing {
            if text.unicodeScalars.count > AppData.maxTextLength {
                model.errorText = "Сообщение слишком длинное"
                return
            }
            model.change { $0.edit(chatId, messageId: message.id, text: text) }
            editing = nil
            text = ""
            Task { await model.syncNow() }
        } else if model.send(chatId, text: text, attachment: pending, replyToId: replyTo?.id) {
            text = ""
            pending = nil
            replyTo = nil
        }
    }
}

struct ForwardView: View {
    let model: AppModel
    let choose: (String) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List(model.data.chatList()) { chat in
                Button {
                    choose(chat.id)
                    dismiss()
                } label: {
                    HStack {
                        AvatarView(id: chat.id, name: chat.title, size: 36, saved: chat.kind == .saved)
                        Text(chat.title)
                    }
                }
            }
            .navigationTitle("Переслать")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
        }
    }
}

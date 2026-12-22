import Foundation
import Observation
import SkipFuse
import SvyazkaCore

@MainActor @Observable final class AppModel {
    private(set) var data: AppData
    var openChatId: String?
    var typing: Set<String> = []
    var errorText: String?
    var connectionStatus = ""
    @ObservationIgnored let storage: Storage
    @ObservationIgnored private var isSyncing = false

    init() {
        let storage = Storage(root: URL.applicationSupportDirectory.appendingPathComponent("svyazka"))
        self.storage = storage
        self.data = storage.load()
        storage.removeOrphans(keeping: data)
    }

    func change(_ body: (inout AppData) -> Void) {
        var updated = data
        body(&updated)
        guard updated != data else { return }
        data = updated
        do { try storage.save(data) }
        catch { errorText = "Не удалось сохранить данные: \(error.localizedDescription)" }
    }

    // MARK: Messages

    /// Returns false when nothing was sent, so the composer keeps its contents.
    @discardableResult
    func send(_ chatId: String, text: String, attachment: Attachment? = nil, replyToId: String? = nil) -> Bool {
        if text.unicodeScalars.count > AppData.maxTextLength {
            errorText = "Сообщение длиннее \(AppData.maxTextLength) символов"
            return false
        }
        var sent: Message?
        change { data in
            data.openChat(with: chatId)
            sent = data.send(chatId, text: text, attachment: attachment, replyToId: replyToId)
        }
        guard let message = sent else { return false }
        afterSend(chatId, message)
        return true
    }

    func forward(_ message: Message, to chatId: String) {
        change { data in
            data.openChat(with: chatId)
            data.forward(message, to: chatId)
        }
        if let last = data.chat(chatId)?.lastMessage { afterSend(chatId, last) }
    }

    private func afterSend(_ chatId: String, _ message: Message) {
        if data.contact(chatId)?.isRemote == true {
            Task { await syncNow() }
        } else if data.settings.autoReply, let chat = data.chat(chatId), chat.kind != .saved,
                  let author = chat.memberIds.randomElement() {
            Task { await reply(to: message, in: chatId, from: author) }
        }
    }

    /// Test contacts answer so the app can be tried without a server.
    private func reply(to message: Message, in chatId: String, from author: String) async {
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard data.chat(chatId)?.message(message.id) != nil else { return }
        change { $0.markOutgoingRead(chatId) }
        typing.insert(chatId)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        typing.remove(chatId)
        // The message or the chat may be gone by now.
        guard data.chat(chatId)?.message(message.id) != nil else { return }
        let text = AppData.autoReply(to: message, seed: data.chat(chatId)?.messages.count ?? 0)
        let isOpen = openChatId == chatId
        change { $0.receive(chatId, Message(senderId: author, text: text), isOpen: isOpen) }
    }

    func opened(_ chatId: String) {
        openChatId = chatId
        change { $0.markRead(chatId) }
    }

    func closed(_ chatId: String, draft: String) {
        if openChatId == chatId { openChatId = nil }
        change { data in
            if !draft.isEmpty { data.openChat(with: chatId) }
            data.setDraft(chatId, draft)
        }
    }

    // MARK: Files

    func importFile(_ url: URL, name: String?, mimeType: String?) -> Attachment? {
        do {
            let type = (mimeType ?? "").isEmpty ? nil : mimeType
            let attachment = try storage.importFile(at: url, name: name, mimeType: type)
            #if os(Android)
            // The system picker left a temporary copy in the cache. Never do this on iOS,
            // where the URL points at the user's own file.
            try? FileManager.default.removeItem(at: url)
            #endif
            return attachment
        } catch FileError.tooLarge {
            errorText = "Файл больше 25 МБ"
        } catch {
            errorText = "Не удалось прочитать файл: \(error.localizedDescription)"
        }
        return nil
    }

    func clearUnusedFiles() {
        storage.removeOrphans(keeping: data)
    }

    func resetDemo() {
        change { $0.resetDemo() }
        storage.removeOrphans(keeping: data)
    }

    // MARK: Server

    func connect(server: String, invite: String) async {
        connectionStatus = "Подключение…"
        do {
            let account = try await SyncClient.register(server: server, invite: invite,
                                                        name: data.settings.myName, role: data.settings.myRole)
            change { $0.account = account; $0.cursor = 0 }
            await syncNow()
        } catch {
            connectionStatus = describe(error)
        }
    }

    func disconnect() {
        change { $0.disconnect() }
        connectionStatus = ""
    }

    func syncNow() async {
        guard data.account != nil, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let engine = SyncEngine(storage: storage, read: { self.data },
                                write: { self.change($0) }, openChatId: { self.openChatId })
        do {
            try await engine.run()
            connectionStatus = data.account == nil ? "" : "Подключено"
        } catch {
            if data.account != nil { connectionStatus = describe(error) }
        }
    }

    func syncLoop() async {
        while !Task.isCancelled {
            await syncNow()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    private func describe(_ error: Error) -> String {
        switch error as? SyncError {
        case .badURL: return "Адрес должен начинаться с http:// или https://"
        case .unauthorized: return "Неверный код приглашения или доступ отозван"
        case .rejected: return "Сервер отклонил запрос"
        default: return "Сервер недоступен"
        }
    }
}

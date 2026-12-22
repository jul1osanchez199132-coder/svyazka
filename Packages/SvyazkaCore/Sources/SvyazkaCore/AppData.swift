import Foundation

/// The whole persistent state. All changes go through these methods so they can be tested without UI.
public struct AppData: Codable, Equatable, Sendable {
    public static let myId = "me"
    public static let savedId = "saved"
    /// Same limit as the server, which counts Unicode scalars.
    public static let maxTextLength = 8000

    public var contacts: [Contact] = []
    public var chats: [Chat] = []
    public var settings = Settings()
    public var account: Account?
    public var outbox: [OutboxItem] = []
    public var cursor: Int = 0

    public init() {}

    // MARK: Queries

    public func contact(_ id: String) -> Contact? { contacts.first { $0.id == id } }
    public func chat(_ id: String) -> Chat? { chats.first { $0.id == id } }

    public func senderName(_ id: String) -> String {
        id == Self.myId ? settings.myName : (contact(id)?.name ?? "Неизвестный")
    }

    public func chatList(archived: Bool = false, unreadOnly: Bool = false,
                         kind: ChatKind? = nil, query: String = "") -> [Chat] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return chats.filter { chat in
            // Search looks everywhere, including the archive.
            (needle.isEmpty ? chat.isArchived == archived :
                chat.title.lowercased().contains(needle)
                || chat.messages.contains { $0.text.lowercased().contains(needle)
                    || ($0.attachment?.fileName.lowercased().contains(needle) ?? false) })
                && (!unreadOnly || chat.unread > 0)
                && (kind == nil || chat.kind == kind)
        }.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.sortDate > $1.sortDate
        }
    }

    public var totalUnread: Int {
        chats.filter { !$0.isMuted && !$0.isArchived }.reduce(0) { $0 + $1.unread }
    }

    // MARK: Chats

    private mutating func update(_ chatId: String, _ body: (inout Chat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == chatId }) else { return }
        body(&chats[index])
    }

    /// Returns the id of the direct chat with a contact, creating it on first use.
    @discardableResult
    public mutating func openChat(with contactId: String) -> String? {
        if chat(contactId) != nil { return contactId }
        guard let contact = contact(contactId) else { return nil }
        chats.append(Chat(id: contact.id, kind: .direct, title: contact.name, memberIds: [contact.id]))
        return contact.id
    }

    /// Groups are local: only test contacts can be members.
    public mutating func createGroup(title: String, memberIds: [String]) -> String? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let members = memberIds.filter { contact($0)?.isRemote == false }
        guard !name.isEmpty, !members.isEmpty else { return nil }
        let chat = Chat(id: "g:" + UUID().uuidString, kind: .group, title: name, memberIds: members)
        chats.append(chat)
        return chat.id
    }

    public mutating func togglePin(_ chatId: String) { update(chatId) { $0.isPinned.toggle() } }
    public mutating func toggleMute(_ chatId: String) { update(chatId) { $0.isMuted.toggle() } }
    public mutating func toggleArchive(_ chatId: String) { update(chatId) { $0.isArchived.toggle() } }
    public mutating func setDraft(_ chatId: String, _ text: String) { update(chatId) { $0.draft = text } }
    public mutating func clearHistory(_ chatId: String) {
        dropQueued(chatId)
        update(chatId) { $0.messages = []; $0.unread = 0; $0.pinnedMessageId = nil }
    }

    public mutating func deleteChat(_ chatId: String) {
        guard chatId != Self.savedId else { return }
        dropQueued(chatId)
        chats.removeAll { $0.id == chatId }
    }

    /// Deletions already requested must still reach the other side.
    private mutating func dropQueued(_ chatId: String) {
        outbox.removeAll { $0.event.to == chatId && $0.event.type != .delete }
    }

    public mutating func markRead(_ chatId: String) {
        guard let chat = chat(chatId), chat.unread > 0 else { return }
        update(chatId) { $0.unread = 0 }
        if let last = chat.messages.last(where: { !$0.isOutgoing }) {
            enqueue(chatId, .read, last.id)
        }
    }

    // MARK: Messages

    private func isRemote(_ chatId: String) -> Bool { contact(chatId)?.isRemote == true }

    private mutating func enqueue(_ chatId: String, _ type: EventType, _ messageId: String,
                                  text: String? = nil, emoji: String? = nil) {
        guard isRemote(chatId) else { return }
        outbox.append(OutboxItem(event: Event(to: chatId, type: type, messageId: messageId, text: text, emoji: emoji)))
    }

    @discardableResult
    public mutating func send(_ chatId: String, text: String, attachment: Attachment? = nil,
                              replyToId: String? = nil, forwardedFrom: String? = nil,
                              date: Date = Date()) -> Message? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard chat(chatId) != nil, !body.isEmpty || attachment != nil,
              body.unicodeScalars.count <= Self.maxTextLength else { return nil }
        let remote = isRemote(chatId)
        let message = Message(senderId: Self.myId, text: body, date: date,
                              status: remote ? .sending : (chatId == Self.savedId ? .read : .sent),
                              attachment: attachment, replyToId: replyToId, forwardedFrom: forwardedFrom)
        update(chatId) { $0.messages.append(message); $0.isArchived = false }
        if remote {
            let event = Event(to: chatId, type: .message, messageId: message.id, text: body,
                              replyTo: replyToId, ts: date.timeIntervalSince1970)
            outbox.append(OutboxItem(event: event, attachment: attachment))
        }
        return message
    }

    public mutating func edit(_ chatId: String, messageId: String, text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let old = chat(chatId)?.message(messageId), old.isOutgoing, old.forwardedFrom == nil,
              body != old.text, body.unicodeScalars.count <= Self.maxTextLength,
              !body.isEmpty || old.attachment != nil else { return }
        update(chatId) { chat in
            guard let i = chat.messages.firstIndex(where: { $0.id == messageId }) else { return }
            chat.messages[i].text = body
            chat.messages[i].isEdited = true
        }
        // A message that has not left yet is simply rewritten in the queue.
        if let i = outbox.firstIndex(where: { $0.event.messageId == messageId && $0.event.type == .message }) {
            outbox[i].event.text = body
        }
        // Sent even when the original is still queued: it may be in flight right now.
        enqueue(chatId, .edit, messageId, text: body)
    }

    public mutating func delete(_ chatId: String, messageId: String) {
        guard chat(chatId)?.message(messageId) != nil else { return }
        let mine = chat(chatId)?.message(messageId)?.isOutgoing == true
        remove(chatId, messageId)
        outbox.removeAll { $0.event.messageId == messageId }
        // For other people's messages deletion is only local.
        if mine { enqueue(chatId, .delete, messageId) }
    }

    private mutating func remove(_ chatId: String, _ messageId: String) {
        update(chatId) { chat in
            if let i = chat.messages.firstIndex(where: { $0.id == messageId }) {
                if !chat.messages[i].isOutgoing && i >= chat.messages.count - chat.unread {
                    chat.unread -= 1
                }
                chat.messages.remove(at: i)
            }
            if chat.pinnedMessageId == messageId { chat.pinnedMessageId = nil }
        }
    }

    public mutating func forward(_ message: Message, to chatId: String) {
        let origin = message.forwardedFrom ?? senderName(message.senderId)
        var attachment = message.attachment
        attachment?.remoteId = nil // the new recipient needs their own upload
        send(chatId, text: message.text, attachment: attachment, forwardedFrom: origin)
    }

    public mutating func react(_ chatId: String, messageId: String, emoji: String) {
        var result: String?
        update(chatId) { chat in
            guard let i = chat.messages.firstIndex(where: { $0.id == messageId }) else { return }
            chat.messages[i].reaction = chat.messages[i].reaction == emoji ? nil : emoji
            result = chat.messages[i].reaction
        }
        enqueue(chatId, .reaction, messageId, emoji: result ?? "")
    }

    public mutating func togglePinMessage(_ chatId: String, messageId: String) {
        update(chatId) { $0.pinnedMessageId = $0.pinnedMessageId == messageId ? nil : messageId }
    }

    /// Stores a message from someone else.
    public mutating func receive(_ chatId: String, _ message: Message, isOpen: Bool) {
        guard let chat = chat(chatId), chat.message(message.id) == nil else { return }
        update(chatId) {
            $0.messages.append(message)
            if !isOpen { $0.unread += 1 }
        }
    }

    /// The reader has seen everything up to `messageId`; without it, everything sent before `date`.
    public mutating func markOutgoingRead(_ chatId: String, upTo messageId: String? = nil, date: Date = Date()) {
        update(chatId) { chat in
            let limit = chat.messages.firstIndex { $0.id == messageId }
            for i in chat.messages.indices where chat.messages[i].isOutgoing && chat.messages[i].status != .failed {
                let seen = limit.map { i <= $0 } ?? (chat.messages[i].date <= date)
                if seen { chat.messages[i].status = .read }
            }
        }
    }

    // MARK: Sync

    public mutating func setStatus(_ chatId: String, messageId: String, _ status: DeliveryStatus) {
        update(chatId) { chat in
            guard let i = chat.messages.firstIndex(where: { $0.id == messageId }) else { return }
            if chat.messages[i].status != .read { chat.messages[i].status = status }
        }
    }

    /// Call after the server accepted (`ok`) or permanently rejected an outbox item.
    public mutating func finish(_ item: OutboxItem, ok: Bool) {
        outbox.removeAll { $0.id == item.id }
        if item.event.type == .message {
            setStatus(item.event.to, messageId: item.event.messageId, ok ? .sent : .failed)
        }
    }

    public mutating func retry(_ chatId: String, messageId: String) {
        guard let m = chat(chatId)?.message(messageId), m.status == .failed, isRemote(chatId) else { return }
        setStatus(chatId, messageId: messageId, .sending)
        let event = Event(to: chatId, type: .message, messageId: m.id, text: m.text,
                          replyTo: m.replyToId, ts: m.date.timeIntervalSince1970)
        outbox.append(OutboxItem(event: event, attachment: m.attachment))
    }

    /// Applies an incoming event. Safe to call twice. Edits and deletes only work on the sender's own messages.
    public mutating func apply(_ event: Event, attachment: Attachment?, openChatId: String?) {
        guard let from = event.from, contact(from) != nil else { return }
        let existing = chat(from)?.message(event.messageId)
        switch event.type {
        case .message:
            guard existing == nil, openChat(with: from) != nil else { return }
            let message = Message(id: event.messageId, senderId: from, text: event.text ?? "",
                                  date: Date(timeIntervalSince1970: event.ts),
                                  attachment: attachment, replyToId: event.replyTo)
            receive(from, message, isOpen: openChatId == from)
            if openChatId == from { enqueue(from, .read, message.id) }
        case .edit:
            guard existing?.senderId == from, let text = event.text else { return }
            update(from) { chat in
                guard let i = chat.messages.firstIndex(where: { $0.id == event.messageId }) else { return }
                chat.messages[i].text = text
                chat.messages[i].isEdited = true
            }
        case .delete:
            guard existing?.senderId == from else { return }
            remove(from, event.messageId)
        case .read:
            markOutgoingRead(from, upTo: event.messageId, date: Date(timeIntervalSince1970: event.ts))
        case .reaction:
            update(from) { chat in
                guard let i = chat.messages.firstIndex(where: { $0.id == event.messageId }) else { return }
                let emoji = event.emoji ?? ""
                chat.messages[i].reaction = emoji.isEmpty ? nil : emoji
            }
        }
    }

    /// Merges the server directory into contacts.
    public mutating func mergeDirectory(_ users: [Contact]) {
        for user in users where user.id != account?.userId {
            if let i = contacts.firstIndex(where: { $0.id == user.id }) {
                contacts[i] = user
            } else {
                contacts.append(user)
            }
            update(user.id) { $0.title = user.name }
        }
    }

    /// Replaces local demo content, keeping settings and everything that belongs to the server.
    public mutating func resetDemo(now: Date = Date()) {
        var fresh = AppData.seeded(now: now)
        let remote = Set(contacts.filter(\.isRemote).map(\.id))
        fresh.contacts += contacts.filter(\.isRemote)
        fresh.chats += chats.filter { remote.contains($0.id) }
        fresh.settings = settings
        fresh.account = account
        fresh.outbox = outbox
        fresh.cursor = cursor
        self = fresh
    }

    public mutating func disconnect() {
        let remote = Set(contacts.filter(\.isRemote).map(\.id))
        contacts.removeAll { remote.contains($0.id) }
        chats.removeAll { remote.contains($0.id) }
        outbox = []
        cursor = 0
        account = nil
    }
}

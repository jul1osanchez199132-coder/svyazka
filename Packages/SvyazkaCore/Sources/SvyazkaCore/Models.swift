import Foundation

public struct Contact: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var role: String
    public var phone: String
    public var isOnline: Bool
    public var lastSeen: Date
    /// True for colleagues that live on the sync server.
    public var isRemote: Bool

    public init(id: String, name: String, role: String = "", phone: String = "",
                isOnline: Bool = false, lastSeen: Date = Date(), isRemote: Bool = false) {
        self.id = id; self.name = name; self.role = role; self.phone = phone
        self.isOnline = isOnline; self.lastSeen = lastSeen; self.isRemote = isRemote
    }
}

public struct Attachment: Codable, Hashable, Sendable {
    public var fileName: String
    /// Path relative to the app's file directory (absolute paths change between installs).
    public var path: String
    public var size: Int
    public var mimeType: String
    public var remoteId: String?

    public init(fileName: String, path: String, size: Int, mimeType: String, remoteId: String? = nil) {
        self.fileName = fileName; self.path = path; self.size = size
        self.mimeType = mimeType; self.remoteId = remoteId
    }

    public var isImage: Bool { mimeType.hasPrefix("image/") }
}

public enum DeliveryStatus: String, Codable, Sendable { case sending, sent, read, failed }

public struct Message: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var senderId: String
    public var text: String
    public var date: Date
    public var status: DeliveryStatus
    public var attachment: Attachment?
    public var replyToId: String?
    public var forwardedFrom: String?
    public var isEdited: Bool
    public var reaction: String?

    public init(id: String = UUID().uuidString, senderId: String, text: String, date: Date = Date(),
                status: DeliveryStatus = .sent, attachment: Attachment? = nil,
                replyToId: String? = nil, forwardedFrom: String? = nil) {
        self.id = id; self.senderId = senderId; self.text = text; self.date = date
        self.status = status; self.attachment = attachment; self.replyToId = replyToId
        self.forwardedFrom = forwardedFrom; self.isEdited = false
    }

    public var isOutgoing: Bool { senderId == AppData.myId }

    public var preview: String {
        if !text.isEmpty { return text }
        if let attachment { return attachment.isImage ? "🖼 Фото" : "📎 " + attachment.fileName }
        return ""
    }
}

public enum ChatKind: String, Codable, Sendable { case direct, group, saved }

public struct Chat: Codable, Identifiable, Hashable, Sendable {
    /// Direct chats use the contact id, so there is at most one per contact.
    public var id: String
    public var kind: ChatKind
    public var title: String
    public var memberIds: [String]
    public var messages: [Message]
    public var unread: Int
    public var isPinned: Bool
    public var isMuted: Bool
    public var isArchived: Bool
    public var pinnedMessageId: String?
    public var draft: String
    public var createdAt: Date

    public init(id: String, kind: ChatKind, title: String, memberIds: [String] = [], createdAt: Date = Date()) {
        self.id = id; self.kind = kind; self.title = title; self.memberIds = memberIds
        self.messages = []; self.unread = 0; self.isPinned = false; self.isMuted = false
        self.isArchived = false; self.draft = ""; self.createdAt = createdAt
    }

    public var lastMessage: Message? { messages.last }
    public var sortDate: Date { messages.last?.date ?? createdAt }
    public func message(_ id: String?) -> Message? { messages.first { $0.id == id } }
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable { case system, light, dark }

public struct Settings: Codable, Hashable, Sendable {
    public var theme: ThemeMode = .system
    public var accent: Int = 0
    public var wallpaper: Int = 0
    public var textSize: Double = 16
    public var bubbleRadius: Double = 16
    public var sendByReturn: Bool = false
    public var autoReply: Bool = true
    public var myName: String = "Вы"
    public var myRole: String = "Сотрудник"
    public var myPhone: String = ""
    public init() {}
}

public struct Account: Codable, Hashable, Sendable {
    public var serverURL: String
    public var userId: String
    public var token: String
    public init(serverURL: String, userId: String, token: String) {
        self.serverURL = serverURL; self.userId = userId; self.token = token
    }
}

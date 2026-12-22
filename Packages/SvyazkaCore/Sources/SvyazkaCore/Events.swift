import Foundation

public enum EventType: String, Codable, Sendable { case message, edit, delete, read, reaction }

public struct RemoteFile: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var size: Int
    public var mime: String
    public init(id: String, name: String, size: Int, mime: String) {
        self.id = id; self.name = name; self.size = size; self.mime = mime
    }
}

/// The wire format shared with the server. Outgoing events set `to`; incoming carry `seq` and `from`.
public struct Event: Codable, Hashable, Sendable {
    public var seq: Int?
    public var from: String?
    public var to: String
    public var type: EventType
    public var messageId: String
    public var text: String?
    public var file: RemoteFile?
    public var replyTo: String?
    public var emoji: String?
    public var ts: Double

    public init(to: String, type: EventType, messageId: String, text: String? = nil, file: RemoteFile? = nil,
                replyTo: String? = nil, emoji: String? = nil, ts: Double = Date().timeIntervalSince1970,
                seq: Int? = nil, from: String? = nil) {
        self.to = to; self.type = type; self.messageId = messageId; self.text = text; self.file = file
        self.replyTo = replyTo; self.emoji = emoji; self.ts = ts; self.seq = seq; self.from = from
    }
}

public struct OutboxItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var event: Event
    /// Local file still to be uploaded before the event can be sent.
    public var attachment: Attachment?
    public init(event: Event, attachment: Attachment? = nil, id: String = UUID().uuidString) {
        self.id = id; self.event = event; self.attachment = attachment
    }
}

import Foundation

/// One sync round. State is reached through `read`/`write` so the user can keep
/// typing while requests are in flight: every step re-reads the latest data.
@MainActor
public struct SyncEngine {
    let storage: Storage
    let read: () -> AppData
    let write: ((inout AppData) -> Void) -> Void
    let openChatId: () -> String?

    public init(storage: Storage, read: @escaping () -> AppData,
                write: @escaping ((inout AppData) -> Void) -> Void, openChatId: @escaping () -> String?) {
        self.storage = storage; self.read = read; self.write = write; self.openChatId = openChatId
    }

    public func run() async throws {
        guard let account = read().account else { return }
        let client = SyncClient(account: account)
        let users = try await client.directory()
        // The user may have disconnected while we were waiting.
        guard read().account == account else { return }
        write { $0.mergeDirectory(users) }
        try await flush(client)
        try await pull(client)
        try await flush(client) // read receipts created by pull
    }

    private func flush(_ client: SyncClient) async throws {
        while read().account == client.account, var item = read().outbox.first {
            do {
                if let attachment = item.attachment, item.event.file == nil {
                    let url = storage.url(for: attachment)
                    guard let contents = try? Data(contentsOf: url) else { throw SyncError.rejected(0) }
                    let file = try await client.upload(contents, attachment: attachment, to: item.event.to)
                    item.event.file = file
                    // Remember the upload so a failed send does not repeat it.
                    write { data in
                        if let i = data.outbox.firstIndex(where: { $0.id == item.id }) { data.outbox[i].event.file = file }
                    }
                }
                // Deleted or edited while uploading: take the latest text, or drop it.
                guard let current = read().outbox.first(where: { $0.id == item.id }) else { continue }
                item.event.text = current.event.text
                try await client.send(item.event)
                write { $0.finish(item, ok: true) }
            } catch SyncError.rejected {
                write { $0.finish(item, ok: false) }
            }
        }
    }

    private func pull(_ client: SyncClient) async throws {
        let events = try await client.events(after: read().cursor)
        for event in events {
            // A colleague may have registered after the directory was fetched. Leave the cursor
            // where it is: the next round knows them and receives the event again.
            if let from = event.from, from != client.account.userId, read().contact(from) == nil { return }
            var attachment: Attachment?
            if let file = event.file, event.type == .message,
               read().chat(event.from ?? "")?.message(event.messageId) == nil {
                do {
                    let contents = try await client.download(file.id)
                    attachment = try storage.store(contents, name: file.name, mimeType: file.mime)
                    attachment?.remoteId = file.id
                } catch SyncError.rejected {
                    attachment = nil
                } catch FileError.tooLarge {
                    attachment = nil
                }
            }
            guard read().account == client.account else { return }
            var event = event
            if event.file != nil && attachment == nil && (event.text ?? "").isEmpty {
                event.text = "Файл недоступен"
            }
            let open = openChatId()
            write { data in
                data.apply(event, attachment: attachment, openChatId: open)
                data.cursor = max(data.cursor, event.seq ?? data.cursor)
            }
        }
    }
}

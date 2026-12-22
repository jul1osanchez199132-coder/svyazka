import XCTest
@testable import SvyazkaCore

/// Runs only against a real server: SVYAZKA_URL=http://127.0.0.1:8765 SVYAZKA_INVITE=code swift test
@MainActor
final class EndToEndTests: XCTestCase {
    final class Device {
        var data = AppData.seeded()
        let storage = Storage(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var open: String?

        @MainActor func sync() async throws {
            try await SyncEngine(storage: storage, read: { self.data },
                                 write: { $0(&self.data) }, openChatId: { self.open }).run()
        }
    }

    func testTwoDevicesExchangeMessagesAndFiles() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["SVYAZKA_URL"], let invite = env["SVYAZKA_INVITE"] else {
            throw XCTSkip("no server configured")
        }
        do {
            _ = try await SyncClient.register(server: url, invite: "wrong", name: "x", role: "")
            XCTFail("wrong invite accepted")
        } catch { XCTAssertEqual(error as? SyncError, .unauthorized) }

        let a = Device(), b = Device()
        a.data.account = try await SyncClient.register(server: url, invite: invite, name: "Алиса", role: "QA")
        b.data.account = try await SyncClient.register(server: url, invite: invite, name: "Боб", role: "Dev")
        let aId = a.data.account!.userId, bId = b.data.account!.userId
        try await a.sync()
        XCTAssertEqual(a.data.contact(bId)?.name, "Боб")
        XCTAssertNil(a.data.contact(aId))

        a.data.openChat(with: bId)
        let file = try a.storage.store(Data("отчёт".utf8), name: "отчёт за ноябрь.txt")
        let message = a.data.send(bId, text: "Привет", attachment: file)!
        try await a.sync()
        XCTAssertTrue(a.data.outbox.isEmpty)
        XCTAssertEqual(a.data.chat(bId)?.lastMessage?.status, .sent)

        try await b.sync()
        let received = try XCTUnwrap(b.data.chat(aId)?.lastMessage)
        XCTAssertEqual(received.text, "Привет")
        XCTAssertEqual(received.attachment?.fileName, "отчёт за ноябрь.txt")
        XCTAssertEqual(try Data(contentsOf: b.storage.url(for: received.attachment!)), Data("отчёт".utf8))
        XCTAssertEqual(b.data.chat(aId)?.unread, 1)

        b.data.markRead(aId)
        b.data.react(aId, messageId: received.id, emoji: "👍")
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(a.data.chat(bId)?.message(message.id)?.status, .read)
        XCTAssertEqual(a.data.chat(bId)?.message(message.id)?.reaction, "👍")

        a.data.edit(bId, messageId: message.id, text: "Исправлено")
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.data.chat(aId)?.lastMessage?.text, "Исправлено")

        a.data.delete(bId, messageId: message.id)
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.data.chat(aId)?.messages.count, 0)
        XCTAssertEqual(b.data.chat(aId)?.unread, 0)
    }
}

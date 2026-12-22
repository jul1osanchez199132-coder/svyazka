import XCTest
@testable import SvyazkaCore

final class CoreTests: XCTestCase {
    var data = AppData.seeded()

    private func remote() {
        data.account = Account(serverURL: "http://x", userId: "u0", token: "t")
        data.mergeDirectory([Contact(id: "u1", name: "Удалённый", isRemote: true),
                             Contact(id: "u0", name: "Я сам", isRemote: true)])
        data.openChat(with: "u1")
    }

    func testSeedIsConsistent() {
        XCTAssertEqual(data.contacts.count, 7)
        XCTAssertEqual(data.chatList().first?.kind, .group) // pinned first
        XCTAssertEqual(data.totalUnread, 6)
        XCTAssertTrue(data.outbox.isEmpty)
        XCTAssertNil(data.contact("u0"))
    }

    func testSendTrimsAndRejectsEmpty() {
        XCTAssertNil(data.send("anna", text: "  \n "))
        XCTAssertNil(data.send("nobody", text: "hi"))
        XCTAssertEqual(data.send("anna", text: " hi ")?.text, "hi")
        XCTAssertTrue(data.outbox.isEmpty)
    }

    func testEditAndDeleteOnlyOwnMessages() {
        let incoming = data.chat("anna")!.messages[0]
        data.edit("anna", messageId: incoming.id, text: "подмена")
        XCTAssertEqual(data.chat("anna")!.messages[0].text, incoming.text)
        let mine = data.send("anna", text: "a")!
        data.togglePinMessage("anna", messageId: mine.id)
        data.edit("anna", messageId: mine.id, text: "b")
        XCTAssertEqual(data.chat("anna")!.message(mine.id)?.isEdited, true)
        data.delete("anna", messageId: mine.id)
        XCTAssertNil(data.chat("anna")!.message(mine.id))
        XCTAssertNil(data.chat("anna")!.pinnedMessageId)
    }

    func testDeletingUnreadLowersCounter() {
        let chat = data.chat("vera")!
        data.delete("vera", messageId: chat.messages.last!.id)
        XCTAssertEqual(data.chat("vera")!.unread, 1)
    }

    func testSavedCannotBeDeletedAndGroupNeedsMembers() {
        data.deleteChat(AppData.savedId)
        XCTAssertNotNil(data.chat(AppData.savedId))
        XCTAssertNil(data.createGroup(title: "x", memberIds: []))
        XCTAssertNil(data.createGroup(title: "  ", memberIds: ["anna"]))
    }

    func testSearchFindsArchived() {
        data.toggleArchive("anna")
        XCTAssertFalse(data.chatList().contains { $0.id == "anna" })
        XCTAssertTrue(data.chatList(query: "отчёт").contains { $0.id == "anna" })
        XCTAssertEqual(data.chatList(archived: true).map(\.id), ["anna"])
    }

    func testForwardKeepsOrigin() {
        let m = data.chat("anna")!.messages[0]
        data.forward(m, to: AppData.savedId)
        XCTAssertEqual(data.chat(AppData.savedId)!.lastMessage?.forwardedFrom, "Анна Смирнова")
    }

    func testRemoteOutbox() {
        remote()
        let m = data.send("u1", text: "one")!
        XCTAssertEqual(m.status, .sending)
        data.edit("u1", messageId: m.id, text: "two")
        XCTAssertEqual(data.outbox.map(\.event.type), [.message, .edit])
        XCTAssertEqual(data.outbox[0].event.text, "two")
        data.finish(data.outbox[0], ok: false)
        XCTAssertEqual(data.chat("u1")!.lastMessage?.status, .failed)
        data.retry("u1", messageId: m.id)
        XCTAssertEqual(data.outbox.last?.event.type, .message)
        data.delete("u1", messageId: m.id)
        XCTAssertEqual(data.outbox.map(\.event.type), [.delete])
    }

    func testIncomingEventsAreIdempotentAndScoped() {
        remote()
        let event = Event(to: "u0", type: .message, messageId: "m1", text: "hi", seq: 1, from: "u1")
        data.apply(event, attachment: nil, openChatId: nil)
        data.apply(event, attachment: nil, openChatId: nil)
        XCTAssertEqual(data.chat("u1")!.messages.count, 1)
        XCTAssertEqual(data.chat("u1")!.unread, 1)
        let mine = data.send("u1", text: "mine")!
        data.apply(Event(to: "u0", type: .delete, messageId: mine.id, from: "u1"), attachment: nil, openChatId: nil)
        XCTAssertNotNil(data.chat("u1")!.message(mine.id))
        data.finish(data.outbox.last!, ok: true)
        data.apply(Event(to: "u0", type: .read, messageId: mine.id, from: "u1"), attachment: nil, openChatId: nil)
        XCTAssertEqual(data.chat("u1")!.message(mine.id)?.status, .read)
        data.apply(Event(to: "u0", type: .message, messageId: "x", text: "?", from: "stranger"), attachment: nil, openChatId: nil)
        XCTAssertNil(data.chat("stranger"))
    }

    func testClearingKeepsRequestedDeletions() {
        remote()
        let m = data.send("u1", text: "one")!
        data.finish(data.outbox[0], ok: true)
        data.delete("u1", messageId: m.id)
        data.send("u1", text: "two")
        data.deleteChat("u1")
        XCTAssertEqual(data.outbox.map(\.event.type), [.delete])
    }

    func testTooLongTextIsRejected() {
        let limit = AppData.maxTextLength
        XCTAssertNil(data.send("anna", text: String(repeating: "a", count: limit + 1)))
        XCTAssertNotNil(data.send("anna", text: String(repeating: "a", count: limit)))
    }

    func testReadReceiptStopsAtTheMessageSeen() {
        remote()
        let first = data.send("u1", text: "one")!
        let second = data.send("u1", text: "two")!
        data.apply(Event(to: "u0", type: .read, messageId: first.id, from: "u1"), attachment: nil, openChatId: nil)
        XCTAssertEqual(data.chat("u1")!.message(first.id)?.status, .read)
        XCTAssertEqual(data.chat("u1")!.message(second.id)?.status, .sending)
    }

    func testResetDemoKeepsServerData() {
        remote()
        data.send("u1", text: "keep")
        data.send("anna", text: "drop")
        data.cursor = 7
        data.resetDemo()
        XCTAssertEqual(data.chat("u1")?.messages.count, 1)
        XCTAssertEqual(data.chat("anna")?.messages.count, 3)
        XCTAssertEqual(data.outbox.count, 1)
        XCTAssertEqual(data.cursor, 7)
    }

    func testDisconnectRemovesRemoteOnly() {
        remote()
        data.disconnect()
        XCTAssertNil(data.chat("u1"))
        XCTAssertNotNil(data.chat("anna"))
        XCTAssertNil(data.account)
    }

    func testSafeName() {
        XCTAssertEqual(Storage.safeName("../../etc/passwd"), "_.._etc_passwd")
        XCTAssertEqual(Storage.safeName(".."), "file")
        let long = Storage.safeName(String(repeating: "я", count: 300) + ".pdf")
        XCTAssertLessThanOrEqual(long.utf8.count, 255)
        XCTAssertTrue(long.hasSuffix(".pdf"))
    }

    func testStorageRoundTripCorruptionAndOrphans() throws {
        let storage = Storage(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: storage.root) }
        let file = try storage.store(Data("abc".utf8), name: "a.txt")
        data.send("anna", text: "", attachment: file)
        try storage.save(data)
        XCTAssertEqual(storage.load().chat("anna")?.lastMessage?.attachment?.size, 3)
        _ = try storage.store(Data("zz".utf8), name: "b.txt")
        XCTAssertEqual(storage.usedBytes, 5)
        XCTAssertEqual(storage.removeOrphans(keeping: data), 1)
        XCTAssertEqual(storage.usedBytes, 3)
        try Data("{".utf8).write(to: storage.root.appendingPathComponent("state.json"))
        XCTAssertEqual(storage.load().contacts.count, 7)
        let names = try FileManager.default.contentsOfDirectory(atPath: storage.root.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("state-broken") })
        XCTAssertThrowsError(try storage.store(Data(count: Storage.maxFileSize + 1), name: "big"))
    }

    func testFormat() {
        XCTAssertEqual(Format.size(512), "512 Б")
        XCTAssertEqual(Format.size(1536), "1,5 КБ")
        XCTAssertEqual(Format.size(1024 * 1024 - 1), "1 МБ")
        XCTAssertEqual(Format.initials("анна смирнова"), "АС")
        XCTAssertEqual(Format.day(Date().addingTimeInterval(-86400)), "Вчера")
    }

    func testClientRejectsBadURL() {
        XCTAssertThrowsError(try SyncClient.url("example.com", "/x"))
        XCTAssertThrowsError(try SyncClient.url("file:///etc", "/x"))
        XCTAssertEqual(try SyncClient.url("http://h:8080/", "/x").absoluteString, "http://h:8080/x")
    }
}

import Foundation

extension AppData {
    /// Demo colleagues and conversations for first launch.
    public static func seeded(now: Date = Date()) -> AppData {
        var data = AppData()
        let people: [(String, String, String, Bool)] = [
            ("anna", "Анна Смирнова", "Руководитель проектов", true),
            ("boris", "Борис Козлов", "Backend-разработчик", false),
            ("vera", "Вера Орлова", "Дизайнер", true),
            ("gleb", "Глеб Никитин", "Системный администратор", false),
            ("daria", "Дарья Волкова", "Бухгалтерия", true),
            ("egor", "Егор Павлов", "Тестировщик", false),
            ("zhanna", "Жанна Белова", "HR", true),
        ]
        data.contacts = people.enumerated().map { i, p in
            Contact(id: p.0, name: p.1, role: p.2, phone: "+7 900 000-00-0\(i + 1)",
                    isOnline: p.3, lastSeen: now.addingTimeInterval(Double(-(i + 1)) * 1800))
        }
        var saved = Chat(id: savedId, kind: .saved, title: "Избранное", createdAt: now.addingTimeInterval(-90000))
        saved.messages = [Message(senderId: myId, text: "Сюда можно пересылать важные сообщения и файлы.",
                                  date: now.addingTimeInterval(-90000), status: .read)]
        data.chats = [saved]

        func talk(_ chatId: String, _ lines: [(String, String, Double)], unread: Int = 0) {
            guard let i = data.chats.firstIndex(where: { $0.id == chatId }) else { return }
            data.chats[i].messages = lines.map {
                Message(senderId: $0.0, text: $0.1, date: now.addingTimeInterval(-$0.2 * 60),
                        status: $0.0 == myId ? .read : .sent)
            }
            data.chats[i].unread = unread
        }
        for id in ["anna", "boris", "vera", "daria"] { data.openChat(with: id) }
        talk("anna", [("anna", "Доброе утро! Как продвигается релиз?", 190),
                      (myId, "Почти готово, вечером пришлю сборку.", 180),
                      ("anna", "Отлично. Не забудь про отчёт 🙂", 12)], unread: 1)
        talk("boris", [(myId, "Борис, API задеплоил?", 1500), ("boris", "Да, на тестовом стенде.", 1490)])
        talk("vera", [("vera", "Отправила новые макеты на проверку", 75), ("vera", "Посмотри, когда сможешь", 74)], unread: 2)
        talk("daria", [("daria", "Нужен акт за ноябрь", 4400), (myId, "Сделаю сегодня", 4390)])

        if let group = data.createGroup(title: "Команда проекта", memberIds: ["anna", "boris", "vera", "egor"]) {
            talk(group, [("egor", "Нашёл баг в авторизации", 50), ("boris", "Смотрю", 45),
                         ("anna", "Созвон не нужен, пишите сюда", 40)], unread: 3)
            data.togglePin(group)
        }
        return data
    }

    public static func autoReply(to message: Message, seed: Int) -> String {
        if let file = message.attachment {
            return file.isImage ? "Фото получил, спасибо!" : "Файл «\(file.fileName)» получил, посмотрю."
        }
        let text = message.text.lowercased()
        if text.contains("привет") || text.contains("добр") { return "Привет! Чем могу помочь?" }
        if text.hasSuffix("?") { return "Хороший вопрос, уточню и напишу." }
        if text.contains("спасибо") { return "Пожалуйста!" }
        let replies = ["Принято 👍", "Хорошо, сделаю.", "Понял, спасибо.", "Отлично!"]
        return replies[((seed % replies.count) + replies.count) % replies.count]
    }
}

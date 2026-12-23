import SwiftUI
import SvyazkaCore

enum Folder: String, CaseIterable, Hashable {
    case all, unread, direct, group

    var title: String {
        switch self {
        case .all: return "Все"
        case .unread: return "Новые"
        case .direct: return "Личные"
        case .group: return "Группы"
        }
    }
}

struct ChatListView: View {
    let model: AppModel
    var archived = false
    @State var query = ""
    @State var folder = Folder.all
    @State var showNewGroup = false
    @State var toDelete: String?

    private var chats: [Chat] {
        model.data.chatList(archived: archived, unreadOnly: folder == .unread,
                            kind: folder == .direct ? .direct : (folder == .group ? .group : nil),
                            query: query)
    }

    var body: some View {
        List {
            if !archived && query.isEmpty {
                // The Android segmented control wraps Russian titles on narrow screens.
                HStack(spacing: 6) {
                    ForEach(Folder.allCases, id: \.self) { item in
                        Button {
                            folder = item
                        } label: {
                            Text(item.title)
                                .font(.subheadline)
                                .lineLimit(1)
                                .foregroundStyle(folder == item ? Color.white : Color.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(folder == item ? Theme.accent(model.data.settings) : Color.gray.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                let count = model.data.chats.filter(\.isArchived).count
                if count > 0 {
                    NavigationLink {
                        ChatListView(model: model, archived: true)
                    } label: {
                        Label("Архив (\(count))", systemImage: "trash")
                    }
                }
            }
            if chats.isEmpty {
                Text("Здесь пока пусто").foregroundStyle(Color.secondary)
            }
            ForEach(chats) { chat in
                NavigationLink(value: ChatRoute(id: chat.id)) {
                    ChatRow(model: model, chat: chat)
                }
                .swipeActions(edge: .leading) {
                    Button(chat.isPinned ? "Открепить" : "Закрепить") { model.change { $0.togglePin(chat.id) } }
                        .tint(Color.blue)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if chat.kind != .saved {
                        Button("Удалить") { toDelete = chat.id }.tint(Color.red)
                        Button(chat.isArchived ? "Вернуть" : "В архив") { model.change { $0.toggleArchive(chat.id) } }
                            .tint(Color.gray)
                    }
                }
                .contextMenu {
                    Button(chat.isPinned ? "Открепить" : "Закрепить") { model.change { $0.togglePin(chat.id) } }
                    Button(chat.isMuted ? "Включить звук" : "Без звука") { model.change { $0.toggleMute(chat.id) } }
                    Button("Прочитано") { model.change { $0.markRead(chat.id) } }
                    if chat.kind != .saved {
                        Button(chat.isArchived ? "Вернуть из архива" : "В архив") {
                            model.change { $0.toggleArchive(chat.id) }
                        }
                        Button("Удалить чат", role: .destructive) { toDelete = chat.id }
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Поиск")
        .navigationTitle(archived ? "Архив" : "Связка")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNewGroup = true
                } label: {
                    Image(systemName: "pencil")
                }
            }
        }
        .sheet(isPresented: $showNewGroup) { NewGroupView(model: model) }
        .confirmationDialog("Удалить чат и всю переписку?", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let id = toDelete { model.change { $0.deleteChat(id) } }
                toDelete = nil
            }
        }
    }
}

struct ChatRow: View {
    let model: AppModel
    let chat: Chat

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(id: chat.id, name: chat.title, saved: chat.kind == .saved)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(chat.title).font(.headline).lineLimit(1)
                    if chat.isMuted { Text("🔕").font(.caption) }
                    Spacer()
                    if let last = chat.lastMessage {
                        Text(Format.listDate(last.date)).font(.caption).foregroundStyle(Color.secondary)
                    }
                }
                HStack(spacing: 4) {
                    preview.font(.subheadline).lineLimit(1)
                    Spacer()
                    if chat.unread > 0 {
                        Text("\(chat.unread)")
                            .font(.caption)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(chat.isMuted ? Color.gray : Theme.accent(model.data.settings))
                            .clipShape(Capsule())
                    } else if chat.isPinned {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if model.typing.contains(chat.id) {
            Text("печатает…").foregroundStyle(Theme.accent(model.data.settings))
        } else if !chat.draft.isEmpty {
            Text("Черновик: " + chat.draft).foregroundStyle(Color.red)
        } else if let last = chat.lastMessage {
            let author = last.isOutgoing ? "Вы: " : (chat.kind == .group ? model.data.senderName(last.senderId) + ": " : "")
            Text(author + last.preview).foregroundStyle(Color.secondary)
        } else {
            Text("Нет сообщений").foregroundStyle(Color.secondary)
        }
    }
}

struct NewGroupView: View {
    let model: AppModel
    @Environment(\.dismiss) var dismiss
    @State var title = ""
    @State var selected: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                TextField("Название группы", text: $title)
                Section("Участники") {
                    ForEach(model.data.contacts.filter { !$0.isRemote }) { contact in
                        Button {
                            if selected.contains(contact.id) { selected.remove(contact.id) }
                            else { selected.insert(contact.id) }
                        } label: {
                            HStack {
                                Text(contact.name)
                                Spacer()
                                if selected.contains(contact.id) { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Новая группа")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Создать") {
                        model.change { _ = $0.createGroup(title: title, memberIds: Array(selected)) }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || selected.isEmpty)
                }
            }
        }
    }
}

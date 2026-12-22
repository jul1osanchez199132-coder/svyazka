import SwiftUI
import SvyazkaCore

struct ContactsView: View {
    let model: AppModel
    @State var query = ""
    @State var adding = false
    @State var info: Contact?

    private var contacts: [Contact] {
        model.data.contacts
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || $0.role.localizedCaseInsensitiveContains(query) }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            ForEach(contacts) { contact in
                NavigationLink(value: ChatRoute(id: contact.id)) {
                    HStack(spacing: 12) {
                        AvatarView(id: contact.id, name: contact.name, size: 40)
                        VStack(alignment: .leading) {
                            Text(contact.name).font(.headline)
                            Text(contact.role + (contact.isOnline ? " · в сети" : ""))
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
                .contextMenu {
                    Button("Информация") { info = contact }
                }
                .swipeActions {
                    Button("Инфо") { info = contact }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Имя или должность")
        .navigationTitle("Контакты")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    adding = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $adding) { AddContactView(model: model) }
        .sheet(isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) {
            NavigationStack {
                ContactInfoView(model: model, contactId: info?.id ?? "")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Готово") { info = nil } }
                    }
            }
        }
    }
}

struct AddContactView: View {
    let model: AppModel
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var role = ""
    @State var phone = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Имя и фамилия", text: $name)
                TextField("Должность", text: $role)
                TextField("Телефон", text: $phone).keyboardType(.phonePad)
                Text("Локальный тестовый контакт. Коллеги с сервера появляются сами.").font(.caption)
            }
            .navigationTitle("Новый контакт")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        let contact = Contact(id: "c:" + UUID().uuidString,
                                              name: name.trimmingCharacters(in: .whitespaces),
                                              role: role, phone: phone)
                        model.change { $0.contacts.append(contact) }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct ContactInfoView: View {
    let model: AppModel
    let contactId: String

    var body: some View {
        Form {
            if let contact = model.data.contact(contactId) {
                HStack {
                    AvatarView(id: contact.id, name: contact.name, size: 72)
                    VStack(alignment: .leading) {
                        Text(contact.name).font(.title3)
                        Text(contact.role).foregroundStyle(Color.secondary)
                    }
                }
                if !contact.phone.isEmpty {
                    Section("Телефон") { Text(contact.phone) }
                }
                Section("Общие файлы") {
                    let files = model.data.chat(contactId)?.messages.compactMap(\.attachment) ?? []
                    if files.isEmpty { Text("Нет файлов").foregroundStyle(Color.secondary) }
                    ForEach(files, id: \.path) { file in
                        HStack {
                            Text(file.fileName).lineLimit(1)
                            Spacer()
                            Text(Format.size(file.size)).font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Информация")
    }
}

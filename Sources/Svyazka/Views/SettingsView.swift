import SwiftUI
import SvyazkaCore

extension AppModel {
    func binding<Value>(_ key: WritableKeyPath<SvyazkaCore.Settings, Value>) -> Binding<Value> {
        Binding(get: { self.data.settings[keyPath: key] },
                set: { value in self.change { $0.settings[keyPath: key] = value } })
    }
}

struct SettingsView: View {
    let model: AppModel
    @State var confirmReset = false

    var body: some View {
        Form {
            Section {
                NavigationLink { AppearanceView(model: model) } label: { Label("Оформление", systemImage: "heart.fill") }
                NavigationLink { StorageView(model: model) } label: { Label("Данные и память", systemImage: "info.circle") }
                NavigationLink { ServerView(model: model) } label: { Label("Сервер", systemImage: "arrow.clockwise.circle") }
            }
            Section("Чаты") {
                Toggle("Отправка по Enter", isOn: model.binding(\.sendByReturn))
                Toggle("Автоответы тестовых контактов", isOn: model.binding(\.autoReply))
            }
            Section {
                Button("Восстановить тестовые данные", role: .destructive) { confirmReset = true }
            }
            Section("О приложении") {
                Text("Связка 1.0 — корпоративный мессенджер")
            }
        }
        .navigationTitle("Настройки")
        .confirmationDialog("Вся локальная переписка будет заменена тестовой", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) { model.resetDemo() }
        }
    }
}

struct AppearanceView: View {
    let model: AppModel
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        let settings = model.data.settings
        Form {
            Section("Предпросмотр") {
                VStack(spacing: 8) {
                    preview("Доброе утро! Отчёт готов?", outgoing: false)
                    preview("Да, отправляю файлом.", outgoing: true)
                }
                .padding(10)
                .background(Theme.wallpaper(settings.wallpaper, dark: colorScheme == .dark))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Section("Тема") {
                Picker("Тема", selection: model.binding(\.theme)) {
                    Text("Системная").tag(ThemeMode.system)
                    Text("Светлая").tag(ThemeMode.light)
                    Text("Тёмная").tag(ThemeMode.dark)
                }
                .pickerStyle(.segmented)
            }
            Section("Акцентный цвет") {
                ForEach(0..<Theme.accents.count, id: \.self) { index in
                    Button {
                        model.change { $0.settings.accent = index }
                    } label: {
                        HStack {
                            Circle().fill(Theme.accents[index]).frame(width: 24, height: 24)
                            Text(Theme.accentNames[index])
                            Spacer()
                            if settings.accent == index { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section("Фон чата") {
                ForEach(0..<Theme.wallpaperNames.count, id: \.self) { index in
                    Button {
                        model.change { $0.settings.wallpaper = index }
                    } label: {
                        HStack {
                            Circle().fill(Theme.wallpaper(index, dark: colorScheme == .dark))
                                .frame(width: 24, height: 24)
                            Text(Theme.wallpaperNames[index])
                            Spacer()
                            if settings.wallpaper == index { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section("Размер текста: \(Int(settings.textSize))") {
                Slider(value: model.binding(\.textSize), in: 12.0...24.0, step: 1.0)
            }
            Section("Скругление сообщений: \(Int(settings.bubbleRadius))") {
                Slider(value: model.binding(\.bubbleRadius), in: 0.0...22.0, step: 1.0)
            }
        }
        .navigationTitle("Оформление")
    }

    private func preview(_ text: String, outgoing: Bool) -> some View {
        HStack {
            if outgoing { Spacer() }
            Text(text)
                .font(.system(size: model.data.settings.textSize))
                .padding(10)
                .background(Theme.bubble(outgoing: outgoing, dark: colorScheme == .dark))
                .clipShape(RoundedRectangle(cornerRadius: model.data.settings.bubbleRadius))
            if !outgoing { Spacer() }
        }
    }
}

struct StorageView: View {
    let model: AppModel

    var body: some View {
        Form {
            Section("Использование") {
                Text("Вложения: " + Format.size(model.storage.usedBytes))
                Text("Сообщений: \(model.data.chats.reduce(0) { $0 + $1.messages.count })")
            }
            Section {
                Button("Удалить неиспользуемые файлы") { model.clearUnusedFiles() }
            }
            Text("Максимальный размер файла — 25 МБ.").font(.caption)
        }
        .navigationTitle("Данные и память")
    }
}

struct ServerView: View {
    let model: AppModel
    @State var server = "http://"
    @State var invite = ""
    @State var confirm = false

    var body: some View {
        Form {
            if let account = model.data.account {
                Section("Подключение") {
                    Text(account.serverURL)
                    Text(model.connectionStatus)
                }
                Section {
                    Button("Отключиться", role: .destructive) { confirm = true }
                }
            } else {
                Section("Сервер компании") {
                    TextField("Адрес", text: $server).keyboardType(.URL).autocorrectionDisabled()
                    TextField("Код приглашения", text: $invite).autocorrectionDisabled()
                }
                Section {
                    Button("Подключиться") {
                        Task { await model.connect(server: server, invite: invite) }
                    }
                    .disabled(invite.isEmpty || model.connectionStatus == "Подключение…")
                    Text(model.connectionStatus)
                    Text("Имя и должность берутся из профиля. По http:// переписка идёт без шифрования.")
                        .font(.caption)
                }
            }
        }
        .navigationTitle("Сервер")
        .confirmationDialog("Переписка с коллегами будет удалена с устройства", isPresented: $confirm,
                            titleVisibility: .visible) {
            Button("Отключиться", role: .destructive) { model.disconnect() }
        }
    }
}

struct ProfileView: View {
    let model: AppModel

    var body: some View {
        Form {
            HStack {
                AvatarView(id: AppData.myId, name: model.data.settings.myName, size: 72)
                VStack(alignment: .leading) {
                    Text(model.data.settings.myName).font(.title3)
                    Text(model.data.settings.myRole).foregroundStyle(Color.secondary)
                }
            }
            Section("Имя") { TextField("Имя", text: model.binding(\.myName)) }
            Section("Должность") { TextField("Должность", text: model.binding(\.myRole)) }
            Section("Телефон") { TextField("Телефон", text: model.binding(\.myPhone)).keyboardType(.phonePad) }
            NavigationLink(value: ChatRoute(id: AppData.savedId)) {
                Label("Избранное", systemImage: "star.fill")
            }
            if model.data.account != nil {
                Text("Новое имя увидят после повторного подключения к серверу.").font(.caption)
            }
        }
        .navigationTitle("Профиль")
    }
}

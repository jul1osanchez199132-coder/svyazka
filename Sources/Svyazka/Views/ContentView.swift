import SwiftUI
import SvyazkaCore

struct ChatRoute: Hashable { let id: String }

enum AppTab: String, Hashable { case contacts, chats, settings, profile }

struct ContentView: View {
    let model: AppModel
    @State var tab = AppTab.chats

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                ContactsView(model: model)
                    .navigationDestination(for: ChatRoute.self) { ChatView(model: model, chatId: $0.id) }
            }
            .tabItem { Label("Контакты", systemImage: "person.fill") }
            .tag(AppTab.contacts)

            NavigationStack {
                ChatListView(model: model)
                    .navigationDestination(for: ChatRoute.self) { ChatView(model: model, chatId: $0.id) }
            }
            .tabItem { Label("Чаты", systemImage: "envelope.fill") }
            .badge(model.data.totalUnread)
            .tag(AppTab.chats)

            NavigationStack { SettingsView(model: model) }
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)

            NavigationStack {
                ProfileView(model: model)
                    .navigationDestination(for: ChatRoute.self) { ChatView(model: model, chatId: $0.id) }
            }
            .tabItem { Label("Профиль", systemImage: "person.crop.circle.fill") }
            .tag(AppTab.profile)
        }
        .tint(Theme.accent(model.data.settings))
        .preferredColorScheme(scheme)
        .alert("Ошибка", isPresented: Binding(get: { model.errorText != nil },
                                               set: { if !$0 { model.errorText = nil } })) {
            Button("OK") { model.errorText = nil }
        } message: {
            Text(model.errorText ?? "")
        }
    }

    private var scheme: ColorScheme? {
        switch model.data.settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

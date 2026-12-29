import SwiftUI

@main
struct CHDVApp: App {
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase
    @State private var wentBackgroundAt: Date?

    var body: some Scene {
        WindowGroup {
            Group {
                switch app.phase {
                case .boot:
                    BootSplashView()
                case .login:
                    LoginView()
                case .ready:
                    ZStack {
                        MainTabsView()
                        if app.locked {
                            LockView()
                                .transition(.opacity)
                                .zIndex(10)
                        }
                    }
                }
            }
            .id(app.language)
            .environmentObject(app)
            .preferredColorScheme(app.colorScheme)
            .task {
                if app.phase == .boot {
                    await app.start()
                }
            }
            .onOpenURL { url in
                app.handleIncomingURL(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    wentBackgroundAt = Date()
                    BackgroundRefresh.scheduleNext()
                    if app.faceIDEnabled, app.phase == .ready, app.lockDelaySeconds == 0 {
                        app.locked = true
                    }
                } else if newPhase == .active {
                    if let t = wentBackgroundAt {
                        if app.faceIDEnabled, app.phase == .ready, Date().timeIntervalSince(t) >= Double(app.lockDelaySeconds) {
                            app.locked = true
                        }
                    }
                    wentBackgroundAt = nil
                }
            }
        }
    }
}

struct MainTabsView: View {
    @EnvironmentObject var app: AppState
    @State private var tab = 1

    var body: some View {
        TabView(selection: $tab) {
            TasksCenterView(api: app.api)
                .tabItem { Label(tr("Задачи", "Tasks"), systemImage: "checklist") }
                .tag(0)
            SessionsTabView(api: app.api, selectedTab: $tab)
                .tabItem { Label(tr("Сессии", "Sessions"), systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(1)
            ModelsTabView()
                .tabItem { Label(tr("Модели", "Models"), systemImage: "sparkles") }
                .tag(2)
            StudioTabView()
                .tabItem { Label("Студия", systemImage: "photo.artframe") }
                .tag(4)
            SettingsTabView()
                .tabItem { Label(tr("Настройки", "Settings"), systemImage: "gearshape.fill") }
                .tag(3)
        }
        .tint(Brand.accent)
        .onChange(of: app.requestedSessionID) { _, v in
            if v != nil { tab = 1 }
        }
        .onChange(of: app.incomingDraft != nil) { _, v in
            if v { tab = 1 }
        }
    }
}

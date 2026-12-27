import SwiftUI

@main
struct CHDVApp: App {
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase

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
                        SessionsView(api: app.api)
                        if app.locked {
                            LockView()
                                .transition(.opacity)
                                .zIndex(10)
                        }
                    }
                }
            }
            .environmentObject(app)
            .preferredColorScheme(.dark)
            .task {
                if app.phase == .boot {
                    await app.start()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background, app.faceIDEnabled, app.phase == .ready {
                    app.locked = true
                }
            }
        }
    }
}

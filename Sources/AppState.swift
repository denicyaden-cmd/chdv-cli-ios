import Foundation
import SwiftUI
import Combine

@MainActor
final class AppState: ObservableObject {
    enum Phase { case boot, login, ready }

    @Published var phase: Phase = .boot
    @Published var locked = false
    @Published var busy = false
    @Published var loginError: String?
    @Published var loginUser: String

    @Published var faceIDEnabled: Bool { didSet { defaults.set(faceIDEnabled, forKey: "chdv.faceid") } }
    @Published var lockDelaySeconds: Int { didSet { defaults.set(lockDelaySeconds, forKey: "chdv.lockDelay") } }
    @Published var themeMode: String { didSet { defaults.set(themeMode, forKey: "chdv.theme") } }
    @Published var fontSizeChoice: String { didSet { defaults.set(fontSizeChoice, forKey: "chdv.fontSize") } }
    @Published var fontScale: Double { didSet { defaults.set(fontScale, forKey: "chdv.fontScale") } }
    @Published var localNotifyEnabled: Bool { didSet { defaults.set(localNotifyEnabled, forKey: "chdv.localNotify"); LocalNotifier.enabled = localNotifyEnabled; if localNotifyEnabled { LocalNotifier.requestAuthIfNeeded() } } }
    @Published var maxNotifyEnabled: Bool { didSet { defaults.set(maxNotifyEnabled, forKey: "chdv.maxNotify"); applyMaxNotifyFlag() } }
    @Published var workspaceRoot: String { didSet { defaults.set(workspaceRoot, forKey: "chdv.workspaceRoot") } }
    @Published var permissionMode: String { didSet { defaults.set(permissionMode, forKey: "chdv.permMode") } }
    @Published var planMode: Bool { didSet { defaults.set(planMode, forKey: "chdv.planMode") } }
    @Published var thinkingLevel: String { didSet { defaults.set(thinkingLevel, forKey: "chdv.thinking") } }
    @Published var selectedModel: String { didSet { defaults.set(selectedModel, forKey: "chdv.model") } }
    @Published var language: String { didSet { defaults.set(language, forKey: "chdv.lang") } }
    @Published var themePreset: String { didSet { defaults.set(themePreset, forKey: "chdv.themePreset") } }
    @Published var pinnedSessionIDs: [String] { didSet { defaults.set(pinnedSessionIDs, forKey: "chdv.pinned") } }
    @Published var requestedSessionID: String?
    @Published var inChatGenEnabled: Bool { didSet { defaults.set(inChatGenEnabled, forKey: "chdv.inChatGen") } }
    @Published var incomingDraft: IncomingDraft?

    @Published var models: [ModelOption] = []
    @Published var workspaces: [WorkspaceOption] = []
    @Published var checkingConnection = false
    @Published var connectionReport = ""
    @Published var connectionOK = false

    struct IncomingDraft: Equatable {
        let sessionId: String?
        let text: String
        let autoSend: Bool
    }

    struct DraftPayload {
        let text: String
        let autoSend: Bool
    }

    private var initialDrafts: [String: DraftPayload] = [:]

    func registerInitialDraft(sessionId: String, text: String, autoSend: Bool) {
        initialDrafts[sessionId] = DraftPayload(text: text, autoSend: autoSend)
    }

    func takeInitialDraft(sessionId: String) -> DraftPayload? {
        defer { initialDrafts.removeValue(forKey: sessionId) }
        return initialDrafts[sessionId]
    }

    func togglePin(_ id: String) {
        if pinnedSessionIDs.contains(id) { pinnedSessionIDs.removeAll { $0 == id } }
        else { pinnedSessionIDs.append(id) }
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme == "chdvcli" else { return }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        let text = items.first(where: { $0.name == "text" })?.value ?? ""
        let autoSend = (items.first(where: { $0.name == "auto" })?.value == "1")
        let pathPart = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if url.host == "session", !pathPart.isEmpty {
            incomingDraft = IncomingDraft(sessionId: pathPart, text: text, autoSend: autoSend)
        } else if url.host == "session", pathPart.isEmpty, let sid = items.first(where: { $0.name == "id" })?.value {
            incomingDraft = IncomingDraft(sessionId: sid, text: text, autoSend: autoSend)
        } else {
            incomingDraft = IncomingDraft(sessionId: nil, text: text, autoSend: autoSend)
        }
    }

    let api = APIClient()
    private let defaults = UserDefaults.standard

    var colorScheme: ColorScheme? {
        switch themeMode {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    var dynamicTypeSize: DynamicTypeSize {
        switch fontSizeChoice {
        case "small": return .small
        case "large": return .large
        default: return .medium
        }
    }

    init() {
        loginUser = KeychainStore.read(account: "gate_user") ?? "admin"
        faceIDEnabled = defaults.object(forKey: "chdv.faceid") as? Bool ?? true
        lockDelaySeconds = defaults.object(forKey: "chdv.lockDelay") as? Int ?? 0
        themeMode = defaults.string(forKey: "chdv.theme") ?? "dark"
        fontSizeChoice = defaults.string(forKey: "chdv.fontSize") ?? "medium"
        fontScale = defaults.object(forKey: "chdv.fontScale") as? Double ?? 1.0
        let localNotifyDefault = defaults.object(forKey: "chdv.localNotify") as? Bool ?? true
        localNotifyEnabled = localNotifyDefault
        LocalNotifier.enabled = localNotifyDefault
        maxNotifyEnabled = defaults.object(forKey: "chdv.maxNotify") as? Bool ?? true
        workspaceRoot = defaults.string(forKey: "chdv.workspaceRoot") ?? "/home/denya"
        permissionMode = defaults.string(forKey: "chdv.permMode") ?? ""
        planMode = defaults.bool(forKey: "chdv.planMode")
        thinkingLevel = defaults.string(forKey: "chdv.thinking") ?? ""
        selectedModel = defaults.string(forKey: "chdv.model") ?? ""
        language = defaults.string(forKey: "chdv.lang") ?? "ru"
        themePreset = defaults.string(forKey: "chdv.themePreset") ?? "web"
        pinnedSessionIDs = defaults.stringArray(forKey: "chdv.pinned") ?? []
        if !defaults.bool(forKey: "chdv.migratedToAI") {
            defaults.set(true, forKey: "chdv.migratedToAI")
            api.baseURLString = "https://ai.cherfam.ru"
            api.clearAuth()
            let savedRoot = defaults.string(forKey: "chdv.workspaceRoot") ?? ""
            if savedRoot.isEmpty || savedRoot == "/home/den-nout" {
                workspaceRoot = "/home/denya"
            }
            DiagLog.add("миграция сервера приложения на https://ai.cherfam.ru")
        }
        inChatGenEnabled = defaults.object(forKey: "chdv.inChatGen") as? Bool ?? true
        BackgroundRefresh.register()
        CrashLogger.install()
        DiagLog.add("запуск приложения v\(DiagLog.appVersion)")
    }

    func start() async {
        if (try? await api.meta()) != nil {
            DiagLog.add("старт: cookie-сессия активна")
            phase = .ready
            loadModels()
            loadWorkspaces()
            if faceIDEnabled && KeychainStore.read(account: "gate_pass") != nil {
                locked = true
            }
        } else if let u = KeychainStore.read(account: "gate_user"),
                  let p = KeychainStore.read(account: "gate_pass"),
                  (try? await api.login(user: u, password: p)) != nil {
            DiagLog.add("старт: автоматический повторный вход выполнен")
            phase = .ready
            loadModels()
            loadWorkspaces()
        } else {
            DiagLog.add("старт: нужен вход по паролю")
            phase = .login
        }
    }

    func unlockWithBiometrics() async {
        let ok = await BiometricAuth.unlock(reason: "Разблокируйте CHDV CLI")
        guard ok else { return }
        if (try? await api.meta()) != nil {
            locked = false
            phase = .ready
            loadModels()
            return
        }
        if let u = KeychainStore.read(account: "gate_user"),
           let p = KeychainStore.read(account: "gate_pass"),
           (try? await api.login(user: u, password: p)) != nil {
            locked = false
            phase = .ready
            loadModels()
        }
    }

    func signIn(user: String, password: String, serverURL: String? = nil) async {
        if let serverURL {
            let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { api.baseURLString = trimmed }
        }
        guard !user.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else {
            loginError = "Введите логин и пароль"
            return
        }
        busy = true
        loginError = nil
        defer { busy = false }
        do {
            try await api.login(user: user.trimmingCharacters(in: .whitespaces), password: password)
            KeychainStore.save(user.trimmingCharacters(in: .whitespaces), account: "gate_user")
            KeychainStore.save(password, account: "gate_pass")
            loginUser = user.trimmingCharacters(in: .whitespaces)
            DiagLog.add("вход выполнен успешно")
            phase = .ready
            locked = false
            loadModels()
            loadWorkspaces()
            if localNotifyEnabled { LocalNotifier.requestAuthIfNeeded() }
        } catch {
            DiagLog.add("вход не удался: \(friendly(error))")
            loginError = friendly(error)
        }
    }

    func faceIDLoginFromScreen() async {
        guard let u = KeychainStore.read(account: "gate_user"),
              let p = KeychainStore.read(account: "gate_pass") else { return }
        busy = true
        loginError = nil
        defer { busy = false }
        let ok = await BiometricAuth.unlock(reason: "Войти в CHDV CLI")
        guard ok else { return }
        do {
            try await api.login(user: u, password: p)
            phase = .ready
            locked = false
            loadModels()
        } catch {
            loginError = friendly(error)
        }
    }

    func signOut() {
        DiagLog.add("выход из аккаунта")
        api.clearAuth()
        KeychainStore.delete(account: "gate_user")
        KeychainStore.delete(account: "gate_pass")
        phase = .login
        locked = false
        loginError = nil
    }

    func refreshModelsAsync() async {
        if let list = try? await self.api.models() { self.models = list }
    }

    func loadModels() {
        Task { [weak self] in
            guard let self else { return }
            if let list = try? await self.api.models() { self.models = list }
        }
    }

    func loadWorkspaces() {
        Task { [weak self] in
            guard let self else { return }
            if let list = try? await self.api.workspaces() {
                self.workspaces = list
                if let first = list.first, !self.defaults.bool(forKey: "chdv.workspacePicked") {
                    self.workspaceRoot = self.workspaceRoot.isEmpty ? first.root : self.workspaceRoot
                }
            }
        }
    }

    func syncNotifyFlags() {
        Task { [weak self] in
            guard let self else { return }
            if let list = try? await self.api.sessions() {
                for s in list where s.clientTag == "chdv-ios" {
                    await self.api.tagSessionIOS(sessionId: s.id, maxNotify: self.maxNotifyEnabled)
                }
            }
        }
    }

    func markWorkspacePicked() {
        defaults.set(true, forKey: "chdv.workspacePicked")
    }

    func checkConnection() async {
        checkingConnection = true
        defer { checkingConnection = false }
        let t0 = Date()
        do {
            let m = try await api.meta()
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let ver = m.s("server_version", default: "?")
            connectionOK = true
            connectionReport = "Сервер доступен • версия \(ver) • \(ms) мс"
            DiagLog.add("проверка связи OK: v\(ver), \(ms) мс")
            loadModels()
            loadWorkspaces()
        } catch {
            connectionOK = false
            connectionReport = friendly(error)
            DiagLog.add("проверка связи FAIL: \(connectionReport)")
        }
    }

    private func applyMaxNotifyFlag() {
        Task { [weak self] in
            guard let self else { return }
            if let list = try? await self.api.sessions() {
                for s in list where s.clientTag == "chdv-ios" {
                    await self.api.tagSessionIOS(sessionId: s.id, maxNotify: self.maxNotifyEnabled)
                }
            }
        }
    }

    func friendly(_ error: Error) -> String {
        if error is AuthRequiredError { return "Нужно войти заново (истекла сессия входа)" }
        if let ce = error as? ClientError { return ce.message }
        let s = String(describing: error)
        if s.contains("timed out") { return "Таймаут соединения — сервер выключен или недоступен по сети" }
        return "Нет связи с сервером. Проверьте, что сервер включён и доступен по сети."
    }
}

import Foundation
import Combine

@MainActor
final class AppState: ObservableObject {
    enum Phase { case boot, login, ready }

    @Published var phase: Phase = .boot
    @Published var locked = false
    @Published var busy = false
    @Published var loginError: String?
    @Published var loginUser: String
    @Published var faceIDEnabled: Bool {
        didSet { UserDefaults.standard.set(faceIDEnabled, forKey: "chdv.faceid") }
    }
    @Published var models: [ModelOption] = []

    let api = APIClient()

    var selectedModel: String {
        get { UserDefaults.standard.string(forKey: "chdv.model") ?? "" }
        set {
            UserDefaults.standard.set(newValue, forKey: "chdv.model")
            objectWillChange.send()
        }
    }

    init() {
        loginUser = KeychainStore.read(account: "gate_user") ?? "admin"
        faceIDEnabled = UserDefaults.standard.object(forKey: "chdv.faceid") as? Bool ?? true
    }

    func start() async {
        if (try? await api.meta()) != nil {
            phase = .ready
            loadModels()
            if faceIDEnabled && KeychainStore.read(account: "gate_pass") != nil {
                locked = true
            }
        } else {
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
            phase = .ready
            locked = false
            loadModels()
        } catch {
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
        api.clearAuth()
        KeychainStore.delete(account: "gate_user")
        KeychainStore.delete(account: "gate_pass")
        phase = .login
        locked = false
        loginError = nil
    }

    func loadModels() {
        Task { [weak self] in
            guard let self else { return }
            if let list = try? await self.api.models() {
                self.models = list
            }
        }
    }

    func friendly(_ error: Error) -> String {
        if error is AuthRequiredError { return "Нужно войти заново" }
        if let ce = error as? ClientError { return ce.message }
        return "Не удалось связаться с ноутбуком. Проверьте, что ноутбук включён, и адрес сервера."
    }
}

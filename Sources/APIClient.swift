import Foundation

struct ClientError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct AuthRequiredError: Error {}

struct SessionVM: Identifiable, Hashable {
    let id: String
    let title: String
    let lastPrompt: String
    let workspaceRoot: String
    let updatedAt: String
    let activity: String
    let pendingInteraction: String
    let archived: Bool

    init(json: [String: Any]) {
        id = json.s("id")
        title = json.s("title")
        lastPrompt = json.s("last_prompt")
        workspaceRoot = json.s("workspace_root", default: json.s("cwd", default: "/home/den-nout"))
        updatedAt = json.s("updated_at")
        activity = json.s("activity")
        pendingInteraction = json.s("pending_interaction")
        archived = json.b("archived")
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let l = lastPrompt.split(separator: "\n").first.map(String.init) ?? ""
        let trimmed = l.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return String(trimmed.prefix(60)) }
        return "Новая сессия"
    }

    var statusColorName: String {
        if pendingInteraction != "none" && !pendingInteraction.isEmpty { return "orange" }
        if activity == "running" { return "cyan" }
        return "green"
    }
}

struct ModelOption: Identifiable, Hashable {
    var id: String { alias }
    let alias: String
    let display: String
    let provider: String

    init(json: [String: Any]) {
        alias = json.s("model")
        display = json.s("display_name", default: json.s("model"))
        provider = json.s("provider")
    }
}

final class RedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class APIClient: @unchecked Sendable {
    let cookieStore = HTTPCookieStorage.shared
    private let redirectBlocker = RedirectBlocker()
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = cookieStore
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 120
        return URLSession(configuration: cfg, delegate: redirectBlocker, delegateQueue: nil)
    }()

    var baseURLString: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "chdv.baseURL") ?? ""
            return saved.isEmpty ? "https://cli.cherfam.ru" : saved
        }
        set { UserDefaults.standard.set(newValue, forKey: "chdv.baseURL") }
    }

    private var cleanBase: String {
        var s = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private var cookieHeader: String {
        get { KeychainStore.read(account: "gate_cookie") ?? "" }
        set {
            if newValue.isEmpty { KeychainStore.delete(account: "gate_cookie") }
            else { KeychainStore.save(newValue, account: "gate_cookie") }
        }
    }

    private func normalizeCookie(_ str: String) -> String {
        str.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains("=") }.joined(separator: "; ")
    }

    private func captureCookies(from http: HTTPURLResponse, url: URL, fallbackSetCookie: String?) {
        var fields: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            if let ks = k as? String { fields[ks] = String(describing: v) }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        for c in cookies { cookieStore.setCookie(c) }
        var found: String?
        for c in cookies where c.name == "chdv_gate" { found = "chdv_gate=\(c.value)" }
        if found == nil, let raw = fallbackSetCookie, raw.contains("chdv_gate=") {
            if let r = raw.range(of: "chdv_gate=") {
                let tail = String(raw[r.lowerBound...])
                found = String(tail.split(separator: ";").first ?? "")
            }
        }
        if let f = found { cookieHeader = normalizeCookie(f) }
    }

    private func esc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    func login(user: String, password: String) async throws {
        let clean = cleanBase
        guard let url = URL(string: clean + "/kimi-gate/") else {
            throw ClientError(message: "Некорректный адрес сервера")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("text/html,application/json,*/*", forHTTPHeaderField: "Accept")
        req.httpBody = "login=\(esc(user))&password=\(esc(password))&back=\(esc("/"))".data(using: .utf8)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ClientError(message: "Нет ответа сервера") }
        let bodyText = String(data: data, encoding: .utf8) ?? ""
        if bodyText.contains("Неверный логин") {
            throw ClientError(message: "Неверный логин или пароль")
        }
        captureCookies(from: http, url: url, fallbackSetCookie: http.value(forHTTPHeaderField: "Set-Cookie"))
        do {
            _ = try await meta()
        } catch is AuthRequiredError {
            throw ClientError(message: "Вход отклонён: проверьте логин и пароль")
        }
    }

    func clearAuth() {
        KeychainStore.delete(account: "gate_cookie")
        if let base = URL(string: cleanBase) {
            for c in cookieStore.cookies(for: base) ?? [] { cookieStore.deleteCookie(c) }
        }
        for c in cookieStore.cookies ?? [] where c.name == "chdv_gate" { cookieStore.deleteCookie(c) }
    }

    func wsURLRequest() throws -> URLRequest {
        var wsStr = cleanBase
        if wsStr.hasPrefix("https://") { wsStr = "wss://" + wsStr.dropFirst(8) }
        else if wsStr.hasPrefix("http://") { wsStr = "ws://" + wsStr.dropFirst(7) }
        guard let url = URL(string: wsStr + "/api/v1/ws") else { throw ClientError(message: "Некорректный WS-адрес") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        return req
    }

    func rawSessionForWS() -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = cookieStore
        cfg.httpCookieAcceptPolicy = .always
        return URLSession(configuration: cfg, delegate: redirectBlocker, delegateQueue: nil)
    }

    @discardableResult
    func request(path: String, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 90) async throws -> [String: Any] {
        guard let url = URL(string: cleanBase + "/api/v1" + path) else {
            throw ClientError(message: "Некорректный URL запроса")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let b = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: b, options: [])
        }
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ClientError(message: "Нет ответа от сервера") }
        captureCookies(from: http, url: url, fallbackSetCookie: http.value(forHTTPHeaderField: "Set-Cookie"))
        if http.statusCode == 401 || (300..<400).contains(http.statusCode) {
            throw AuthRequiredError()
        }
        guard let parsed = try? JSONSerialization.jsonObject(with: data),
              let obj = parsed as? [String: Any] else {
            if http.statusCode == 404 { throw ClientError(message: "Маршрут не найден на сервере") }
            throw AuthRequiredError()
        }
        if let code = obj.i("code"), code != 0 {
            let msg = obj.s("msg", default: obj.s("message", default: "Ошибка сервера (\(code))"))
            throw ClientError(message: msg)
        }
        return obj.dict("data")
    }

    func meta() async throws -> [String: Any] {
        try await request(path: "/meta", timeout: 25)
    }

    func sessions() async throws -> [SessionVM] {
        let d = try await request(path: "/sessions", timeout: 30)
        return d.arr("items")
            .map { SessionVM(json: $0) }
            .filter { !$0.id.isEmpty && !$0.archived }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func createSession(workspaceRoot: String) async throws -> String {
        let root = workspaceRoot.isEmpty ? "/home/den-nout" : workspaceRoot
        let body: [String: Any] = ["workspace_root": root]
        let d = try await request(path: "/sessions", method: "POST", body: body, timeout: 45)
        let sid = d.s("id")
        if sid.isEmpty { throw ClientError(message: "Сервер не вернул ID сессии") }
        return sid
    }

    func models() async throws -> [ModelOption] {
        let d = try await request(path: "/models", timeout: 30)
        return d.arr("items")
            .map { ModelOption(json: $0) }
            .filter { !$0.alias.isEmpty }
            .sorted { $0.alias < $1.alias }
    }

    func sendPrompt(sessionId: String, text: String, model: String) async throws -> String {
        var body: [String: Any] = ["content": [["type": "text", "text": text]]]
        if !model.isEmpty { body["model"] = model }
        let d = try await request(path: "/sessions/\(sessionId)/prompts", method: "POST", body: body, timeout: 60)
        return d.s("prompt_id")
    }

    func abortPrompt(sessionId: String, promptId: String) async throws {
        _ = try await request(path: "/sessions/\(sessionId)/prompts/\(promptId):abort", method: "POST", body: [:], timeout: 30)
    }

    func respondApproval(sessionId: String, interactionId: String, decision: String, sessionScope: Bool) async throws {
        var body: [String: Any] = ["kind": "approval", "decision": decision]
        if sessionScope { body["scope"] = "session" }
        _ = try await request(path: "/sessions/\(sessionId)/interactions/\(interactionId)", method: "POST", body: body, timeout: 30)
    }

    func respondQuestion(sessionId: String, interactionId: String, answers: [String: Any]?, dismissed: Bool) async throws {
        var body: [String: Any] = ["kind": "question"]
        if dismissed { body["dismissed"] = true } else { body["answers"] = answers ?? [:] }
        _ = try await request(path: "/sessions/\(sessionId)/interactions/\(interactionId)", method: "POST", body: body, timeout: 30)
    }

    func archiveSessions(ids: [String], restore: Bool = false) async throws {
        let suffix = restore ? "restore" : "archive"
        _ = try await request(path: "/sessions:\(suffix)", method: "POST", body: ["ids": ids], timeout: 30)
    }
}

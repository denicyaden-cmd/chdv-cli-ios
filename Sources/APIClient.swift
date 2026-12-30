import Foundation

struct ClientError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct AuthRequiredError: Error {}

struct WorkspaceOption: Identifiable, Hashable {
    let id: String
    let root: String
    let name: String
    let sessionCount: Int

    init(json: [String: Any]) {
        id = json.s("id")
        root = json.s("root")
        name = json.s("name", default: json.s("root"))
        sessionCount = json.i("session_count") ?? 0
    }
}

struct SessionVM: Identifiable, Hashable {
    let id: String
    let title: String
    let lastPrompt: String
    let workspaceRoot: String
    let updatedAt: String
    let activity: String
    let pendingInteraction: String
    let archived: Bool
    let clientTag: String
    let maxNotifyFlag: Bool

    init(json: [String: Any]) {
        id = json.s("id")
        title = json.s("title")
        lastPrompt = json.s("last_prompt")
        workspaceRoot = json.s("workspace_root", default: json.s("cwd", default: "/home/denya"))
        updatedAt = json.s("updated_at")
        activity = json.s("activity")
        pendingInteraction = json.s("pending_interaction", default: "none")
        archived = json.b("archived")
        let meta = json.dict("metadata")
        clientTag = meta.s("client")
        maxNotifyFlag = meta["max_notify"] as? Bool ?? true
    }

    var isRunning: Bool { activity == "turn" || activity == "running" }
    var hasPending: Bool { !pendingInteraction.isEmpty && pendingInteraction != "none" }
    var updatedAtDate: Date? {
        let f1 = ISO8601DateFormatter(); f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: updatedAt) { return d }
        let f2 = ISO8601DateFormatter(); f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: updatedAt)
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let l = lastPrompt.components(separatedBy: "\n").first ?? ""
        let trimmed = l.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return String(trimmed.prefix(60)) }
        return "Новая сессия"
    }

    var projectShortName: String {
        let parts = workspaceRoot.split(separator: "/")
        return parts.last.map(String.init) ?? workspaceRoot
    }
}

struct ModelOption: Identifiable, Hashable {
    var id: String { alias }
    let alias: String
    let display: String
    let provider: String
    let maxContext: Int

    init(json: [String: Any]) {
        alias = json.s("model")
        display = json.s("display_name", default: json.s("model"))
        provider = json.s("provider")
        maxContext = json.i("max_context_size") ?? 0
    }
}

struct UploadedFile {
    let id: String
    let name: String
    let mimeType: String
    let size: Int
    let localData: Data
    let isImage: Bool
}

final class RedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler completion: @escaping (URLRequest?) -> Void) {
        completion(nil)
    }
}

private final class UploadSessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let buffer = NSMutableData()
    private let onProgress: (@Sendable (Double) -> Void)?
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?

    init(onProgress: (@Sendable (Double) -> Void)?) {
        self.onProgress = onProgress
    }

    func setContinuation(_ c: CheckedContinuation<(Data, HTTPURLResponse), Error>) {
        lock.lock(); continuation = c; lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0, let p = onProgress else { return }
        let ratio = min(1.0, max(0.0, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
        p(ratio)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); buffer.append(data); lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let c = continuation
        continuation = nil
        let data = buffer.copy() as? Data ?? Data()
        lock.unlock()
        guard let c else { return }
        if let error { c.resume(throwing: error); return }
        guard let http = task.response as? HTTPURLResponse else {
            c.resume(throwing: ClientError(message: "Нет ответа сервера при загрузке")); return
        }
        c.resume(returning: (data, http))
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
        cfg.timeoutIntervalForResource = 180
        return URLSession(configuration: cfg, delegate: redirectBlocker, delegateQueue: nil)
    }()

    var baseURLString: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "chdv.baseURL") ?? ""
            return saved.isEmpty ? "https://ai.cherfam.ru" : saved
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
        if found == nil, let raw = fallbackSetCookie, raw.contains("chdv_gate="), let r = raw.range(of: "chdv_gate=") {
            found = String(String(raw[r.lowerBound...]).split(separator: ";").first ?? "")
        }
        if let f = found { cookieHeader = normalizeCookie(f) }
    }

    private func esc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    private func perform(req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ClientError(message: "Нет ответа от сервера") }
        if let url = req.url {
            captureCookies(from: http, url: url, fallbackSetCookie: http.value(forHTTPHeaderField: "Set-Cookie"))
        }
        return (data, http)
    }

    private func decodeEnvelope(data: Data, http: HTTPURLResponse, label: String) throws -> [String: Any] {
        if http.statusCode == 401 || (300..<400).contains(http.statusCode) {
            DiagLog.add("\(label): вход требуется (HTTP \(http.statusCode))")
            throw AuthRequiredError()
        }
        guard let parsed = try? JSONSerialization.jsonObject(with: data), let obj = parsed as? [String: Any] else {
            DiagLog.add("\(label): не-JSON ответ HTTP \(http.statusCode)")
            throw AuthRequiredError()
        }
        if let code = obj.i("code"), code != 0 {
            let msg = obj.s("msg", default: obj.s("message", default: "Ошибка сервера (\(code))"))
            DiagLog.add("\(label): ошибка \(code) — \(String(msg.prefix(100)))")
            throw ClientError(message: msg)
        }
        return obj.dict("data")
    }

    func login(user: String, password: String) async throws {
        cookieHeader = ""
        guard let url = URL(string: cleanBase + "/kimi-gate/") else { throw ClientError(message: "Некорректный адрес сервера") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "login=\(esc(user))&password=\(esc(password))&back=\(esc("/"))".data(using: .utf8)
        let (data, _) = try await perform(req: req)
        let bodyText = String(data: data, encoding: .utf8) ?? ""
        if bodyText.contains("Неверный логин") {
            DiagLog.add("login: неверный логин или пароль")
            throw ClientError(message: "Неверный логин или пароль")
        }
        do {
            _ = try await meta()
        } catch is AuthRequiredError {
            DiagLog.add("login: отклонён после проверки meta")
            throw ClientError(message: "Вход отклонён: проверьте логин и пароль")
        }
    }

    func reloginIfPossible() async -> Bool {
        guard let u = KeychainStore.read(account: "gate_user"),
              let p = KeychainStore.read(account: "gate_pass") else { return false }
        let saved = cookieHeader
        do {
            try await login(user: u, password: p)
            DiagLog.add("relogin: cookie обновлён")
            return true
        } catch {
            cookieHeader = saved
            DiagLog.add("relogin: не удалось — \(error.localizedDescription)")
            return false
        }
    }

    func clearAuth() {
        KeychainStore.delete(account: "gate_cookie")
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
        guard let url = URL(string: cleanBase + "/api/v1" + path) else { throw ClientError(message: "Некорректный URL запроса") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let b = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: b, options: [])
        }
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        return try decodeEnvelope(data: data, http: http, label: "\(method) \(path.prefix(60))")
    }

    func pendingInteractionsList(sessionId: String) async throws -> [InteractionVM] {
        let d = try await request(path: "/sessions/\(sessionId)/interactions", timeout: 20)
        return d.arr("items").map { InteractionVM(raw: $0) }.filter { !$0.id.isEmpty }
    }

    func fsSuggestFiles(sessionId: String, query: String) async throws -> [(path: String, name: String, isDir: Bool)] {
        let d = try await request(path: "/sessions/\(sessionId)/fs:suggest", method: "POST", body: [
            "query": query, "limit": 25, "follow_gitignore": true, "show_hidden": false
        ], timeout: 20)
        return d.arr("items").compactMap { e in
            let p = e.s("path")
            if p.isEmpty { return nil }
            let kind = e.s("kind")
            return (path: p, name: e.s("name", default: (p as NSString).lastPathComponent), isDir: kind == "dir" || kind == "directory")
        }
    }

    func toolsRequest(path: String, method: String = "POST", body: [String: Any] = [:]) async throws -> [String: Any] {
        guard let url = URL(string: cleanBase + "/chdv-git-api" + path) else { throw ClientError(message: "Некорректный URL сервиса") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 180
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        if http.statusCode == 401 || (300..<400).contains(http.statusCode) {
            throw AuthRequiredError()
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientError(message: "Сервис вернул не-JSON ответ (HTTP \(http.statusCode))")
        }
        if !(obj["ok"] as? Bool ?? false) {
            throw ClientError(message: obj.s("error", default: "Операция не выполнена"))
        }
        return obj
    }

    func postRawTools(path: String, body: Data, extHeader: String = "") async throws -> [String: Any] {
        guard let url = URL(string: cleanBase + "/chdv-git-api" + path) else { throw ClientError(message: "Некорректный URL сервиса") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if !extHeader.isEmpty { req.setValue(extHeader, forHTTPHeaderField: "X-Audio-Ext") }
        req.httpBody = body
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientError(message: "Сервис вернул не-JSON ответ (HTTP \(http.statusCode))")
        }
        if !(obj["ok"] as? Bool ?? false) { throw ClientError(message: obj.s("error", default: "Операция не выполнена")) }
        return obj
    }

    func downloadToolsFile(path: String) async throws -> Data {
        guard let url = URL(string: cleanBase + "/chdv-git-api" + path) else { throw ClientError(message: "Некорректный URL файла") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 180
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        guard http.statusCode == 200, data.count > 100 else { throw ClientError(message: "Файл недоступен (HTTP \(http.statusCode))") }
        return data
    }

    func meta() async throws -> [String: Any] { try await request(path: "/meta", timeout: 20) }

    func sessions(archived: Bool = false) async throws -> [SessionVM] {
        var collected: [SessionVM] = []
        var token = ""
        for _ in 0..<20 {
            var path = archived ? "/sessions?archived=true&page_size=100" : "/sessions?archived=false&page_size=100"
            if !token.isEmpty {
                let enc = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? token
                path += "&page_token=\(enc)"
            }
            let d = try await request(path: path, timeout: 30)
            collected.append(contentsOf: d.arr("items").map { SessionVM(json: $0) }.filter { !$0.id.isEmpty && ($0.archived == archived) })
            let next = d.s("next_page_token")
            if !d.b("has_more") || next.isEmpty { break }
            token = next
        }
        var seen = Set<String>()
        return collected.filter { seen.insert($0.id).inserted }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func createSession(workspaceRoot: String) async throws -> String {
        let root = workspaceRoot.isEmpty ? "/home/denya" : workspaceRoot
        let body: [String: Any] = ["workspace_root": root, "metadata": ["client": "chdv-ios"]]
        let d = try await request(path: "/sessions", method: "POST", body: body, timeout: 45)
        let sid = d.s("id")
        if sid.isEmpty { throw ClientError(message: "Сервер не вернул ID сессии") }
        DiagLog.add("POST /sessions: создана \(sid.prefix(18))")
        return sid
    }

    func tagSessionIOS(sessionId: String, maxNotify: Bool) async {
        do {
            let detail = try await request(path: "/sessions/\(sessionId)", timeout: 15)
            var meta = detail.dict("metadata")
            meta["client"] = "chdv-ios"
            meta["max_notify"] = maxNotify
            let nd = (UserDefaults.standard.object(forKey: "chdv.notifyDone") as? Bool) ?? true
            let nw = (UserDefaults.standard.object(forKey: "chdv.notifyDecision") as? Bool) ?? true
            meta["max_notify_done"] = nd
            meta["max_notify_decision"] = nw
            _ = try? await request(path: "/sessions/\(sessionId)/profile", method: "POST", body: ["metadata": meta], timeout: 15)
        } catch {}
    }

    func renameSession(sessionId: String, title: String) async throws {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ClientError(message: "Название не может быть пустым") }
        _ = try await request(path: "/sessions/\(sessionId)/profile", method: "POST", body: ["title": clean], timeout: 30)
    }

    func workspaces() async throws -> [WorkspaceOption] {
        let d = try await request(path: "/workspaces", timeout: 25)
        return d.arr("items").map { WorkspaceOption(json: $0) }.filter { !$0.root.isEmpty }
    }

    func models() async throws -> [ModelOption] {
        let d = try await request(path: "/models", timeout: 30)
        return d.arr("items").map { ModelOption(json: $0) }
            .filter { !$0.alias.isEmpty }
            .filter { $0.provider != "managed:kimi-code" && !$0.alias.hasPrefix("kimi-code/") }
            .sorted { $0.alias < $1.alias }
    }

    private func performUpload(req: URLRequest, body: Data, onProgress: (@Sendable (Double) -> Void)?) async throws -> (Data, HTTPURLResponse) {
        let delegate = UploadSessionDelegate(onProgress: onProgress)
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = cookieStore
        cfg.httpCookieAcceptPolicy = .always
        let s = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { s.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { cont in
            delegate.setContinuation(cont)
            let task = s.uploadTask(with: req, from: body)
            task.resume()
        }
    }

    func downloadData(path: String, timeout: TimeInterval = 90) async throws -> (Data, String) {
        guard let url = URL(string: cleanBase + "/api/v1" + path) else { throw ClientError(message: "Некорректный URL скачивания") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        guard http.statusCode < 300, http.statusCode >= 200 else {
            throw ClientError(message: "Ошибка скачивания (HTTP \(http.statusCode))")
        }
        let mime = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
        return (data, mime)
    }

    func putPlainText(pathWithQuery: String, body: String) async throws -> [String: Any] {
        guard let url = URL(string: cleanBase + "/api/v1" + pathWithQuery) else { throw ClientError(message: "Некорректный URL записи") }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 60
        req.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        req.httpBody = body.data(using: .utf8)
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, http) = try await perform(req: req)
        return try decodeEnvelope(data: data, http: http, label: "PUT \(pathWithQuery.prefix(40))")
    }

    func uploadFile(data: Data, filename: String, mimeType: String, onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> UploadedFile {
        let boundary = "CHDVBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let safeName = filename.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"name\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(safeName)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        guard let url = URL(string: cleanBase + "/api/v1/files") else { throw ClientError(message: "Некорректный URL файлов") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (respData, http) = try await performUpload(req: req, body: body, onProgress: onProgress)
        let d = try decodeEnvelope(data: respData, http: http, label: "POST /files")
        let fid = d.s("id")
        guard !fid.isEmpty else { throw ClientError(message: "Файл загружен, но сервер не вернул ID") }
        DiagLog.add("POST /files: загружен \(safeName) (\(data.count / 1024) КБ)")
        return UploadedFile(
            id: fid,
            name: d.s("name", default: safeName),
            mimeType: d.s("media_type", default: mimeType),
            size: d.i("size") ?? data.count,
            localData: data,
            isImage: mimeType.hasPrefix("image/")
        )
    }

    func buildPromptBody(text: String, model: String, permissionMode: String, planMode: Bool, thinking: String, attachments: [UploadedFile], extras: PromptExtras? = nil) -> [String: Any] {
        var content: [[String: Any]] = []
        if !text.isEmpty || attachments.isEmpty {
            content.append(["type": "text", "text": text.isEmpty ? "Смотри вложение" : text])
        }
        for att in attachments {
            if att.isImage {
                content.append(["type": "image", "source": ["kind": "file", "file_id": att.id], "name": att.name])
            } else {
                content.append(["type": "file", "file_id": att.id, "name": att.name, "media_type": att.mimeType, "size": att.size])
            }
        }
        var body: [String: Any] = [
            "content": content,
            "metadata": ["client": "chdv-ios"],
        ]
        if !model.isEmpty { body["model"] = model }
        if !permissionMode.isEmpty { body["permission_mode"] = permissionMode }
        if planMode { body["plan_mode"] = true }
        if !thinking.isEmpty { body["thinking"] = thinking }
        if let ex = extras {
            if !ex.goalObjective.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { body["goal_objective"] = ex.goalObjective }
            if !ex.goalControl.isEmpty { body["goal_control"] = ex.goalControl }
            if ex.swarmMode { body["swarm_mode"] = true }
            if !ex.agentId.isEmpty { body["agent_id"] = ex.agentId }
            if !ex.disabledTools.isEmpty { body["disabled_tools"] = Array(ex.disabledTools).sorted() }
        }
        return body
    }

    func sendPrompt(sessionId: String, text: String, model: String, permissionMode: String, planMode: Bool, thinking: String, attachments: [UploadedFile], steer: Bool = false, extras: PromptExtras? = nil) async throws -> String {
        let body = buildPromptBody(text: text, model: model, permissionMode: permissionMode, planMode: planMode, thinking: thinking, attachments: attachments, extras: extras)
        let endpoint = steer ? "/sessions/\(sessionId)/steer" : "/sessions/\(sessionId)/prompts"
        let d = try await request(path: endpoint, method: "POST", body: body, timeout: 60)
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

    func olderTurns(sessionId: String, beforeOrdinal: Int) async throws -> (turns: [[String: Any]], hasMore: Bool) {
        let d = try await request(path: "/sessions/\(sessionId)/agents/main/turns?before_ordinal=\(beforeOrdinal)&page_size=10", timeout: 45)
        return (d.arr("turns"), d.b("has_more"))
    }

    func runSessionAction(sessionId: String, action: String, body: [String: Any] = [:]) async throws {
        _ = try await request(path: "/sessions/\(sessionId):\(action)", method: "POST", body: body, timeout: 90)
        DiagLog.add("session action \(action) выполнено")
    }
}

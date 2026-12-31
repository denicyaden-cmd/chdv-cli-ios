import Foundation
import Combine

struct ChatItem: Identifiable {
    enum Kind { case user, assistant, reasoning, tool, notice }

    var id: String
    var turnId: String
    var kind: Kind
    var text: String
    var output: String
    var inputText: String
    var toolName: String
    var inputSummary: String
    var status: String
    var isError: Bool
    var attachments: [MediaRef] = []
    var localImages: [Data] = []
    var inputDict: [String: Any] = [:]
    var mediaRefs: [MediaRef] = []
    var createdAt: Date? = nil

    var isRunning: Bool { status == "running" }

    var toolPreview: String {
        if !inputSummary.isEmpty { return inputSummary }
        let src = inputText.isEmpty ? output : inputText
        let line = src.components(separatedBy: "\n").first ?? ""
        return String(line.prefix(120))
    }

    static func from(json: [String: Any], turnId: String) -> ChatItem {
        let type = json.s("type")
        let id = json.s("item_id", default: UUID().uuidString)
        let status = json.s("status", default: "ended")
        let createdISO = json.s("created_at", default: json.s("started_at", default: json.s("ended_at")))
        let created = TimeText.parseISO(createdISO)
        var result: ChatItem
        switch type {
        case "user_message":
            var item = ChatItem(id: id, turnId: turnId, kind: .user, text: json.s("text"), output: "", inputText: "", toolName: "", inputSummary: "", status: status, isError: false)
            item.attachments = json.arr("attachments").map { MediaRef.from(json: $0) }
            result = item
        case "assistant_message":
            result = ChatItem(id: id, turnId: turnId, kind: .assistant, text: json.s("text"), output: "", inputText: "", toolName: "", inputSummary: "", status: status, isError: false)
        case "reasoning":
            result = ChatItem(id: id, turnId: turnId, kind: .reasoning, text: json.s("text"), output: "", inputText: "", toolName: "", inputSummary: "", status: status, isError: false)
        case "tool_call":
            let err = json.s("error")
            let out = json.s("output", default: err)
            var item = ChatItem(id: id, turnId: turnId, kind: .tool, text: "", output: out, inputText: json.s("input_text"), toolName: json.s("name", default: "Инструмент"), inputSummary: summarizeInput(json["input"]), status: status, isError: !err.isEmpty)
            item.inputDict = (json["input"] as? [String: Any]) ?? [:]
            item.mediaRefs = json.arr("media").compactMap { m in
                let fid = m.s("file_id")
                return fid.isEmpty ? nil : MediaRef(fileId: fid, name: m.s("name", default: "Файл"), isImage: m.s("kind") == "image", size: 0)
            }
            result = item
        case "notification":
            let title = json.s("title")
            let body = json.s("body")
            result = ChatItem(id: id, turnId: turnId, kind: .notice, text: body.isEmpty ? title : (title + "\n" + body), output: "", inputText: "", toolName: "", inputSummary: "", status: "ended", isError: json.s("severity") == "error")
        default:
            let k = json.s("kind")
            let label = k == "compaction" ? "Контекст диалога сжат" : (k.isEmpty ? "Системное событие" : k)
            result = ChatItem(id: id, turnId: turnId, kind: .notice, text: label, output: "", inputText: "", toolName: "", inputSummary: "", status: "ended", isError: false)
        }
        result.createdAt = created
        return result
    }

    static func placeholder(id: String, turnId: String, field: String, text: String) -> ChatItem {
        let isTool = field != "text"
        var item = ChatItem(id: id, turnId: turnId, kind: isTool ? .tool : .assistant, text: isTool ? "" : text, output: "", inputText: "", toolName: isTool ? "Инструмент" : "", inputSummary: "", status: "running", isError: false)
        if isTool { item.output = text }
        return item
    }

    static func summarizeInput(_ any: Any?, limit: Int = 150) -> String {
        if let str = any as? String {
            let first = str.components(separatedBy: "\n").first ?? ""
            return String(first.prefix(limit))
        }
        if let dict = any as? [String: Any] {
            for key in ["command", "file_path", "path", "pattern", "query", "prompt", "url", "description"] {
                if let v = dict[key] as? String, !v.isEmpty {
                    let first = v.components(separatedBy: "\n").first ?? ""
                    return String(first.prefix(limit))
                }
            }
            if let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
               let s = String(data: data, encoding: .utf8) {
                return String(s.prefix(limit))
            }
        }
        return ""
    }

    static func displayBlock(_ any: Any?) -> String {
        if let str = any as? String { return str }
        if let dict = any as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]),
           let s = String(data: data, encoding: .utf8) { return String(s.prefix(2000)) }
        if let arr = any as? [[String: Any]],
           let data = try? JSONSerialization.data(withJSONObject: arr, options: [.prettyPrinted]),
           let s = String(data: data, encoding: .utf8) { return String(s.prefix(2000)) }
        return summarizeInput(any, limit: 500)
    }
}

struct ChatListEntry: Identifiable {
    let id: String
    let single: ChatItem?
    let group: [ChatItem]
}

struct InteractionVM: Identifiable {
    let raw: [String: Any]
    var id: String { raw.s("interaction_id") }
    var kind: String { raw.s("kind") }

    var toolName: String { raw.dict("request").s("tool_name", default: "Инструмент") }
    var action: String { raw.dict("request").s("action") }
    var displayText: String { ChatItem.displayBlock(raw.dict("request")["tool_input_display"]) }
    var questions: [[String: Any]] { raw.dict("request").arr("questions") }
}

@MainActor
final class ChatViewModel: NSObject, ObservableObject, URLSessionWebSocketDelegate {
    enum ConnState { case connecting, online, offline }

    let sessionId: String
    let api: APIClient

    @Published var items: [ChatItem] = []
    @Published var entries: [ChatListEntry] = []
    @Published var pending: [InteractionVM] = []
    @Published var isRunning = false
    @Published var agentModel = ""
    @Published var contextTokens = 0
    @Published var contextMax = 0
    @Published var hasMoreTurns = false
    @Published var loadingOlder = false
    @Published var connState: ConnState = .connecting
    @Published var suppressConnBanner = false
    @Published var compacting = false
    @Published var errorText: String?
    @Published var noticeText: String?
    @Published var queuedPrompts: [PromptItemInfo] = []
    @Published var activePromptInfo: PromptItemInfo?
    @Published var skills: [SkillInfo] = []
    @Published var promptExtras: PromptExtras = PromptExtras()
    @Published var workspaceRoot: String = ""
    private var lastCacheSave = Date.distantPast
    private var recomputeScheduled = false
    private var lastRecompute = Date.distantPast
    private var didAutoTitle = false

    var sessionTitle = "Сессия"
    var onLocalNotify: ((String, String) -> Void)?

    private var wsTask: URLSessionWebSocketTask?
    private var wsSession: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var recomputeTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var userStopped = false
    private var reconnectDelay: UInt64 = 1_500_000_000
    private var lastActivity = Date()
    private var reconnectAttempts = 0
    private let bootTime = Date()
    private var activeTurnSinceBoot = false
    private var didTagSession = false

    private var turnOrder: [String] = []
    private var turnOrdinals: [String: Int] = [:]
    private var turnItems: [String: [String]] = [:]
    private var itemMap: [String: ChatItem] = [:]
    private var localPending: [ChatItem] = []
    private var activePromptId: String?

    init(sessionId: String, api: APIClient) {
        self.sessionId = sessionId
        self.api = api
        self.promptExtras = PromptExtras.load(sessionId: sessionId)
        super.init()
    }

    func start() {
        if items.isEmpty {
            let cached = ChatCache.loadItems(sessionId: sessionId)
            if !cached.isEmpty { items = cached; entries = makeEntries(from: cached) }
        }
        guard wsTask == nil, !userStopped else { return }
        userStopped = false
        connect()
        Task { await refreshPrompts() }
        Task { await loadSkills() }
        Task {
            if let d = try? await api.request(path: "/sessions/\(sessionId)", timeout: 15) {
                let root = d.s("workspace_root", default: d.s("cwd"))
                if !root.isEmpty { self.workspaceRoot = root }
            }
        }
    }

    func loadSkills() async {
        if let list = try? await api.skills(sessionId: sessionId) {
            skills = list
        }
    }

    func refreshPrompts() async {
        if let res = try? await api.promptQueue(sessionId: sessionId) {
            activePromptInfo = res.active
            queuedPrompts = res.queued
            if res.active != nil { isRunning = true }
        }
    }

    func cancelQueuedPrompt(_ id: String) async {
        do {
            try await api.abortPromptById(sessionId: sessionId, promptId: id)
            await refreshPrompts()
        } catch { errorText = error.localizedDescription }
    }

    func steerQueued(_ ids: [String]) async {
        do {
            try await api.steerQueuedPrompts(sessionId: sessionId, ids: ids)
            await refreshPrompts()
        } catch { errorText = error.localizedDescription }
    }

    func turnIndex(for item: ChatItem) -> Int? { turnOrdinals[item.turnId] }

    func undoTurn(_ turnId: String) async {
        guard !turnId.isEmpty, !turnId.hasPrefix("local") else {
            errorText = "Этот ход ещё не сохранён на сервере"; return
        }
        do {
            try await api.undoTurn(sessionId: sessionId, turnId: turnId)
            isRunning = false
            noticeText = "Ход откачен"
            reconnectNow()
        } catch { errorText = "Не удалось откатить: \(error.localizedDescription)" }
    }

    func forkSession() async -> String? {
        do {
            return try await api.forkSession(sessionId: sessionId)
        } catch {
            errorText = "Не удалось создать копию сессии: \(error.localizedDescription)"
            return nil
        }
    }

    func recentTurnsForHistory() -> [(number: Int, label: String)] {
        let pairs: [(Int, Int)] = turnOrder.compactMap { tid in
            guard let ord = turnOrdinals[tid] else { return nil }
            return (ord, ord)
        }.sorted { $0.0 < $1.0 }
        let slice = Array(pairs.suffix(30))
        return slice.map { (number: $0.0, label: "Ход №\($0.0) (№ в снапшоте)") }
    }

    func stop() {
        userStopped = true
        reconnectTask?.cancel()
        reconnectTask = nil
        teardownSocket()
        connState = .offline
    }

    func reconnectNow() {
        DiagLog.add("WS: ручное переподключение")
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectDelay = 1_500_000_000
        reconnectAttempts = 0
        userStopped = false
        Task { [weak self] in
            guard let self else { return }
            if await self.api.reloginIfPossible() {
                DiagLog.add("WS: сессия входа обновлена перед переподключением")
            }
            guard !self.userStopped else { return }
            self.connect()
        }
    }

    var liveStatusText: String? {
        if !pending.isEmpty { return "Ждёт твоего ответа" }
        if compacting { return "Сжатие контекста…" }
        if isRunning { return "Обработка запроса…" }
        return nil
    }

    func onForeground() {
        let stale = Date().timeIntervalSince(lastActivity) > 25
        if connState != .online || stale {
            reconnectNow()
        }
        Task { await refreshPrompts() }
    }

    private func forceReconnect() {
        guard !userStopped else { return }
        DiagLog.add("WS: принудительное переподключение (таймаут сокета)")
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectDelay = 1_500_000_000
        connect()
    }

    private func teardownSocket() {
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil
        if let t = wsTask {
            t.cancel(with: .goingAway, reason: nil)
            wsTask = nil
        }
        wsSession?.invalidateAndCancel()
        wsSession = nil
    }

    private func connect() {
        guard !userStopped else { return }
        teardownSocket()
        connState = .connecting
        do {
            let req = try api.wsURLRequest()
            let session = api.rawSessionForWS()
            let task = session.webSocketTask(with: req)
            wsSession = session
            wsTask = task
            lastActivity = Date()
            task.resume()
            DiagLog.add("WS: подключение к \(sessionId.prefix(18))")

            receiveTask = Task { [weak self, weak task] in
                guard let task else { return }
                while !Task.isCancelled {
                    do {
                        let msg = try await task.receive()
                        self?.onMessage(msg, from: task)
                    } catch {
                        self?.onSocketClosed(task)
                        return
                    }
                }
            }

            pingTask = Task { [weak self, weak task] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    guard !Task.isCancelled, let self, let task else { return }
                    if Date().timeIntervalSince(self.lastActivity) > 45 {
                        self.forceReconnect()
                        return
                    }
                    task.sendPing { [weak self] err in
                        Task { @MainActor in
                            guard let self else { return }
                            if let err {
                                DiagLog.add("WS: ping ошибка — \(err.localizedDescription)")
                                self.forceReconnect()
                            } else {
                                self.lastActivity = Date()
                            }
                        }
                    }
                }
            }

            sendJSON(["type": "subscribe", "request_id": UUID().uuidString, "session_id": sessionId])
        } catch {
            scheduleReconnect()
        }
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask task: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        Task { @MainActor [weak self] in self?.onSocketClosed(task) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let ws = task as? URLSessionWebSocketTask {
            Task { @MainActor [weak self] in self?.onSocketClosed(ws) }
        }
    }

    private func onSocketClosed(_ task: URLSessionWebSocketTask) {
        guard task === wsTask else { return }
        DiagLog.add("WS: соединение закрыто/оборвалось")
        teardownSocket()
        if !userStopped {
            connState = .offline
            scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard !userStopped, reconnectTask == nil else { return }
        connState = .offline
        reconnectAttempts += 1
        let attempt = reconnectAttempts
        let delay = reconnectDelay
        reconnectDelay = min(10_000_000_000, reconnectDelay * 2)
        DiagLog.add("WS: переподключение через \(Int(delay / 1_000_000_000)) с (попытка \(attempt))")
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self, !self.userStopped else { return }
            self.reconnectTask = nil
            self.reconnectDelay = 1_500_000_000
            if attempt >= 2, await self.api.reloginIfPossible() {
                DiagLog.add("WS: сессия входа обновлена (попытка \(attempt))")
            }
            guard !self.userStopped else { return }
            self.connect()
        }
    }

    private func sendJSON(_ obj: [String: Any]) {
        guard let ws = wsTask,
              let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let text = String(data: data, encoding: .utf8) else { return }
        ws.send(.string(text)) { _ in }
    }

    private func onMessage(_ message: URLSessionWebSocketTask.Message, from task: URLSessionWebSocketTask) {
        guard task === wsTask else { return }
        var data: Data?
        switch message {
        case .string(let s): data = s.data(using: .utf8)
        case .data(let d): data = d
        @unknown default: return
        }
        guard let d = data,
              let parsed = try? JSONSerialization.jsonObject(with: d),
              let obj = parsed as? [String: Any] else { return }
        handleFrame(obj)
    }

    private func handleFrame(_ f: [String: Any]) {
        connState = .online
        suppressConnBanner = false
        lastActivity = Date()
        reconnectAttempts = 0
        let type = f.s("type")
        switch type {
        case "ping":
            sendJSON(["type": "pong"])
        case "response":
            if let code = f.i("code"), code != 0 {
                DiagLog.add("WS response ошибка \(code): \(f.s("msg"))")
                errorText = f.s("msg", default: "Ошибка подписки (\(code))")
            } else {
                DiagLog.add("WS: подписка принята")
                Task { [weak self] in await self?.refreshPending() }
            }
        case "turns":
            rebuildFromSnapshot(f)
            recomputeNow()
        case "turn.started", "turn.ended":
            let t = f.dict("turn")
            Task { [weak self] in try? await Task.sleep(nanoseconds: 500_000_000); await self?.refreshPrompts() }
            let tid = t.s("turn_id")
            ensureTurn(tid, ordinal: t.i("ordinal"))
            if type == "turn.started" {
                isRunning = true
                activeTurnSinceBoot = true
            } else {
                isRunning = false
                compacting = false
                if activeTurnSinceBoot {
                    onLocalNotify?("Ответ готов", sessionTitle)
                    activeTurnSinceBoot = false
                }
                maybeAutoTitle()
            }
            scheduleRecompute()
        case "item.started", "item.ended":
            let raw = f.dict("item")
            let tid = f.s("turn_id", default: raw.s("turn_id"))
            ensureTurn(tid, ordinal: nil)
            let item = ChatItem.from(json: raw, turnId: tid)
            if item.kind == .user {
                localPending.removeAll { $0.id == item.id || $0.text == item.text }
            }
            if let existing = itemMap[item.id], existing.text.count > item.text.count, item.status == "running", existing.status == "running" {
                var merged = item
                merged.text = existing.text
                itemMap[item.id] = merged
            } else {
                itemMap[item.id] = item
            }
            appendItemIdIfNeeded(item.id, to: tid)
            scheduleRecompute()
        case "item.delta":
            let tid = f.s("turn_id")
            let iid = f.s("item_id")
            let field = f.s("field")
            let delta = f.s("delta")
            ensureTurn(tid, ordinal: nil)
            var item = itemMap[iid] ?? ChatItem.placeholder(id: iid, turnId: tid, field: field, text: "")
            item.status = "running"
            if field == "text" { item.text += delta }
            else if field == "input_text" { item.inputText += delta }
            else { item.output += delta }
            itemMap[iid] = item
            appendItemIdIfNeeded(iid, to: tid)
            scheduleRecompute()
        case "item.removed":
            let iid = f.s("item_id")
            if let tid = turnIdContaining(iid) { turnItems[tid]?.removeAll { $0 == iid } }
            itemMap.removeValue(forKey: iid)
            scheduleRecompute()
        case "agent":
            let status = f.s("status")
            isRunning = (status == "running")
            if isRunning { activeTurnSinceBoot = true }
            agentModel = f.s("model")
            compacting = f.b("compacting")
        case "context":
            contextTokens = f.i("context_tokens") ?? 0
            contextMax = f.i("max_context_tokens") ?? 0
        case "interaction":
            upsertInteraction(f)
        case "notice":
            let title = f.s("title")
            let detail = f.s("detail")
            showNotice(detail.isEmpty ? title : "\(title): \(detail)")
        case "turns.failed":
            errorText = f.s("msg", default: "Не удалось загрузить историю чата")
            DiagLog.add("WS turns.failed: \(errorText ?? "")")
        default:
            break
        }
    }

    private func ensureTurn(_ tid: String, ordinal: Int?) {
        guard !tid.isEmpty else { return }
        if turnItems[tid] == nil { turnItems[tid] = [] }
        if !turnOrder.contains(tid) { turnOrder.append(tid) }
        if let o = ordinal { turnOrdinals[tid] = o }
    }

    private func appendItemIdIfNeeded(_ iid: String, to tid: String) {
        if turnItems[tid] == nil { turnItems[tid] = [] }
        if !(turnItems[tid] ?? []).contains(iid) {
            turnItems[tid, default: []].append(iid)
        }
    }

    private func turnIdContaining(_ iid: String) -> String? {
        for (k, v) in turnItems where v.contains(iid) { return k }
        return nil
    }

    private func rebuildFromSnapshot(_ f: [String: Any]) {
        let snapTurns = f.arr("turns")
        hasMoreTurns = f.b("has_more")
        let snapIds = Set(snapTurns.map { $0.s("turn_id") })
        let minSnapOrd = snapTurns.map { $0.i("ordinal") ?? Int.max }.min() ?? Int.max

        // Сохраняем старые страницы, подгруженные пользователем вручную и не входящие в этот снапшот
        let olderIds = turnOrder.filter { tid in
            !snapIds.contains(tid) && (turnOrdinals[tid] ?? Int.max) < minSnapOrd
        }

        var keepItemMap: [String: ChatItem] = [:]
        for tid in olderIds {
            for iid in turnItems[tid] ?? [] {
                if let m = itemMap[iid] { keepItemMap[iid] = m }
            }
        }

        turnOrder = olderIds
        var keepTurnItems: [String: [String]] = [:]
        for tid in olderIds { keepTurnItems[tid] = turnItems[tid] ?? [] }
        turnItems = keepTurnItems
        itemMap = keepItemMap

        var seenUserTexts = Set<String>()
        for turn in snapTurns {
            let tid = turn.s("turn_id")
            ensureTurn(tid, ordinal: turn.i("ordinal"))
            for raw in turn.arr("items") {
                let item = ChatItem.from(json: raw, turnId: tid)
                if item.kind == .user { seenUserTexts.insert(item.text) }
                itemMap[item.id] = item
                turnItems[tid, default: []].append(item.id)
            }
        }
        turnOrder.sort { (turnOrdinals[$0] ?? 0) < (turnOrdinals[$1] ?? 0) }
        localPending.removeAll { seenUserTexts.contains($0.text) }
    }

    private func makeEntries(from list: [ChatItem]) -> [ChatListEntry] {
        var result: [ChatListEntry] = []
        var i = 0
        while i < list.count {
            let first = list[i]
            let summaryOn = UserDefaults.standard.object(forKey: "chdv.toolSummary") as? Bool ?? true
            if !summaryOn && (first.kind == .tool || first.kind == .reasoning) {
                result.append(ChatListEntry(id: "g-" + first.id, single: nil, group: [first]))
                i += 1
            } else if first.kind == .tool || first.kind == .reasoning {
                var run: [ChatItem] = []
                let tid = first.turnId
                while i < list.count, (list[i].kind == .tool || list[i].kind == .reasoning), list[i].turnId == tid {
                    run.append(list[i])
                    i += 1
                }
                if let f = run.first {
                    result.append(ChatListEntry(id: "g-" + f.id, single: nil, group: run))
                }
            } else {
                result.append(ChatListEntry(id: first.id, single: first, group: []))
                i += 1
            }
        }
        return result
    }

    func recomputeNow() {
        recomputeScheduled = false
        lastRecompute = Date()
        var out: [ChatItem] = []
        for tid in turnOrder {
            for iid in turnItems[tid] ?? [] {
                if let item = itemMap[iid] { out.append(item) }
            }
        }
        let presentIds = Set(itemMap.keys)
        for lp in localPending where !presentIds.contains(lp.id) { out.append(lp) }
        items = out
        entries = makeEntries(from: out)
        if Date().timeIntervalSince(lastCacheSave) > 1.5 {
            lastCacheSave = Date()
            ChatCache.saveItems(out, sessionId: sessionId)
        }
    }

    private func scheduleRecompute() {
        guard !recomputeScheduled else { return }
        recomputeScheduled = true
        let elapsed = Date().timeIntervalSince(lastRecompute)
        let delay = max(0.04, 0.12 - elapsed)
        recomputeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.recomputeNow()
        }
    }

    private func upsertInteraction(_ raw: [String: Any]) {
        let vm = InteractionVM(raw: raw)
        if vm.id.isEmpty { return }
        if vm.raw.s("status", default: "pending") == "pending" {
            if let idx = pending.firstIndex(where: { $0.id == vm.id }) {
                pending[idx] = vm
            } else {
                pending.append(vm)
                if Date().timeIntervalSince(bootTime) > 4 {
                    onLocalNotify?(vm.kind == "approval" ? "Агент ждёт разрешения" : "Агент ждёт ответа", sessionTitle)
                }
            }
        } else {
            pending.removeAll { $0.id == vm.id }
        }
    }

    private func showNotice(_ text: String) {
        guard !text.isEmpty else { return }
        noticeText = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.noticeText = nil
        }
    }

    func refreshPending() async {
        do {
            let d = try await api.request(path: "/sessions/\(sessionId)/interactions", timeout: 20)
            pending = d.arr("items").map { InteractionVM(raw: $0) }.filter { !$0.id.isEmpty }
        } catch {}
    }

    private func maybeAutoTitle() {
        let enabled = UserDefaults.standard.object(forKey: "chdv.autoTitle") as? Bool ?? true
        guard enabled, !didAutoTitle else { return }
        didAutoTitle = true
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.api.request(path: "/sessions/\(self.sessionId)/title/generate", method: "POST", body: [:], timeout: 60)
        }
    }

    func loadOlder() async {
        guard !loadingOlder, hasMoreTurns, let minOrd = turnOrdinals.values.min() else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let page = try await api.olderTurns(sessionId: sessionId, beforeOrdinal: minOrd)
            hasMoreTurns = page.hasMore
            var inserted = 0
            for turn in page.turns {
                let tid = turn.s("turn_id")
                guard !turnOrder.contains(tid) else { continue }
                ensureTurn(tid, ordinal: turn.i("ordinal"))
                for raw in turn.arr("items") {
                    let item = ChatItem.from(json: raw, turnId: tid)
                    itemMap[item.id] = item
                    turnItems[tid, default: []].append(item.id)
                }
                inserted += 1
            }
            turnOrder.sort { (turnOrdinals[$0] ?? 0) < (turnOrdinals[$1] ?? 0) }
            recomputeNow()
            DiagLog.add("Подгружено ранних ходов: \(inserted)")
        } catch {
            errorText = error.localizedDescription
            DiagLog.add("loadOlder ошибка: \(error.localizedDescription)")
        }
    }

    func send(text rawText: String, model: String, permissionMode: String, planMode: Bool, thinking: String, attachments: [UploadedFile], maxNotify: Bool, steer: Bool = false) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        errorText = nil
        if !didTagSession {
            didTagSession = true
            Task { await api.tagSessionIOS(sessionId: sessionId, maxNotify: maxNotify) }
        }
        let preview = text
        let tempId = "local-" + UUID().uuidString
        var optimistic = ChatItem(id: tempId, turnId: "local", kind: .user, text: preview, output: "", inputText: "", toolName: "", inputSummary: "", status: "ended", isError: false)
        optimistic.attachments = attachments.map { MediaRef(fileId: $0.id, name: $0.name, isImage: $0.isImage, size: $0.size) }
        optimistic.localImages = attachments.filter { $0.isImage }.map { $0.localData }
        optimistic.createdAt = Date()
        localPending.append(optimistic)
        if !steer { isRunning = true; activeTurnSinceBoot = true }
        recomputeNow()

        do {
            let pid = try await api.sendPrompt(sessionId: sessionId, text: text, model: model, permissionMode: permissionMode, planMode: planMode, thinking: thinking, attachments: attachments, steer: steer, extras: promptExtras)
            if !pid.isEmpty {
                if let idx = localPending.firstIndex(where: { $0.id == tempId }) { localPending[idx].id = pid }
                activePromptId = pid
            }
            recomputeNow()
            await refreshPrompts()
        } catch is AuthRequiredError {
            localPending.removeAll { $0.id == tempId }
            isRunning = false
            recomputeNow()
            errorText = "Сессия входа истекла. Выйдите в Настройках и войдите снова."
        } catch {
            localPending.removeAll { $0.id == tempId }
            isRunning = false
            recomputeNow()
            errorText = error.localizedDescription
            DiagLog.add("send prompt ошибка: \(error.localizedDescription)")
        }
    }

    func abort() {
        let pid = activePromptId
        Task { [weak self] in
            guard let self else { return }
            do {
                if let pid, !pid.isEmpty {
                    try await self.api.abortPrompt(sessionId: self.sessionId, promptId: pid)
                } else {
                    try await self.api.runSessionAction(sessionId: self.sessionId, action: "cancel", body: [:])
                }
            } catch {
                DiagLog.add("abort ошибка: \(error.localizedDescription)")
            }
        }
    }

    func runSessionAction(_ action: String, body: [String: Any] = [:]) async {
        do {
            try await api.runSessionAction(sessionId: sessionId, action: action, body: body)
            noticeText = nil
            if action == "continue" { isRunning = true }
        } catch {
            errorText = error.localizedDescription
            DiagLog.add("действие \(action) ошибка: \(error.localizedDescription)")
        }
    }

    func transcriptMarkdown() -> String {
        var parts: [String] = ["# \(sessionTitle)", ""]
        for it in items {
            switch it.kind {
            case .user:
                parts.append("### Вы\n\n\(it.text)\n")
            case .assistant:
                parts.append("### Ассистент\n\n\(it.text)\n")
            case .tool:
                parts.append("<sub>Инструмент: \(it.toolName) — \(it.toolPreview)</sub>\n")
            default:
                break
            }
        }
        return parts.joined(separator: "\n")
    }

    func respondApproval(_ item: InteractionVM, decision: String, sessionScope: Bool = false) async {
        do {
            try await api.respondApproval(sessionId: sessionId, interactionId: item.id, decision: decision, sessionScope: sessionScope)
            pending.removeAll { $0.id == item.id }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func respondQuestion(_ item: InteractionVM, answers: [String: Any], dismissed: Bool) async {
        do {
            try await api.respondQuestion(sessionId: sessionId, interactionId: item.id, answers: answers, dismissed: dismissed)
            pending.removeAll { $0.id == item.id }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

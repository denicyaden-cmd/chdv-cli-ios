import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct UploadJob: Identifiable {
    let id: UUID
    let name: String
    var progress: Double
}

struct BottomSentinelYKey: PreferenceKey {
    static var defaultValue: CGFloat = 10_000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ChatView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm: ChatViewModel

    @State private var draft = ""
    @FocusState private var inputFocused: Bool
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    @AppStorage("chdv.themePreset") private var themePreset = "web"
    @State private var showPhotoLibrary = false
    @AppStorage("chdv.sendWhileRunning") private var sendWhileRunning = "steer"
    @AppStorage("chdv.toolSummary") private var toolSummary = true
    @State private var userDragging = false
    @State private var nearBottom = true
    @State private var followOutput = true
    @State private var didInitialScroll = false
    @State private var hasUnseenBelow = false
    @State private var scrollBottomRequests = 0
    @State private var scrollViewportH: CGFloat = 700
    @State private var showModels = false
    @State private var showSettings = false
    @State private var confirmCompact = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var attachments: [UploadedFile] = []
    @State private var activeUploads: [UploadJob] = []
    @State private var lastAutoScroll = Date.distantPast
    @State private var pasteTick = false

    @State private var showFileBrowser = false
    @State private var showGit = false
    @State private var showChanges = false
    @State private var showTasksAgents = false
    @State private var showBashSheet = false
    @State private var showNewTaskFromChat = false
    @State private var showContextSheet = false
    @State private var showWebPreview = false
    @State private var showStudio = false
    @State private var inlineGenCards: [InlineGenCard] = []
    @State private var sessionMaxNotify: Bool = true
    @State private var mentionItems: [(path: String, name: String, isDir: Bool)] = []
    @State private var mentionQuery: String? = nil
    @State private var mentionTask: Task<Void, Never>? = nil
    @State private var showChatSearch = false
    @State private var chatSearchQuery = ""
    @State private var chatMatches: [String] = []
    @State private var chatMatchIdx = 0
    @State private var currentMatchId: String? = nil
    @State private var showGoalTools = false

    @State private var editCandidate: ChatItem?
    @State private var undoCandidate: ChatItem?

    let title: String

    init(sessionId: String, api: APIClient, title: String) {
        _vm = StateObject(wrappedValue: ChatViewModel(sessionId: sessionId, api: api))
        self.title = title
    }

    private var lastLen: Int {
        guard let last = vm.items.last else { return 0 }
        return last.text.count + last.output.count + last.inputText.count
    }

    private var hasPendingUploads: Bool { !activeUploads.isEmpty }

    private var baseScreen: some View {
        VStack(spacing: 0) {
            if vm.connState != .online {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text(vm.connState == .connecting ? tr("Подключение к серверу…", "Connecting to server…") : tr("Нет связи с сервером. Переподключение…", "No server connection. Reconnecting…"))
                        .font(.caption)
                    Spacer()
                    Button(tr("Повторить", "Retry")) { vm.reconnectNow() }.font(.caption.weight(.medium))
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Color.orange.opacity(0.14))
            }
            if let err = vm.errorText, !err.isEmpty {
                HStack(alignment: .top) {
                    Text(err).font(.caption).foregroundStyle(Color.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { vm.errorText = nil } label: { Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary) }
                }
                .padding(10).background(Color.red.opacity(0.10))
            }
            if let notice = vm.noticeText {
                Text(notice).font(.caption2).foregroundStyle(Brand.mint)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.mint.opacity(0.08))
            }

            statusStrip
            if showChatSearch { chatSearchBar }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if vm.hasMoreTurns {
                            HStack {
                                Spacer()
                                if vm.loadingOlder { ProgressView().scaleEffect(0.8) }
                                Button(vm.loadingOlder ? "Загружаю…" : tr("Загрузить ранние сообщения", "Load earlier messages")) {
                                    Task { await vm.loadOlder() }
                                }
                                .font(.caption.weight(.medium))
                                .disabled(vm.loadingOlder)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        if vm.items.isEmpty {
                            VStack(spacing: 10) {
                                Image("BrandLogo").resizable().scaledToFit().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 16))
                                Text(vm.connState == .online ? tr("Сообщений пока нет — напишите запрос ниже", "No messages yet — write a request below") : tr("Загрузка истории…", "Loading history…"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.top, 60)
                        }
                        ForEach(vm.entries) { entry in
                            if let single = entry.single {
                                ChatItemRow(item: single, sessionId: vm.sessionId, api: app.api, workspaceRoot: vm.workspaceRoot, onUserAction: handleUserAction)
                                    .id(entry.id)
                                    .background(currentMatchId == entry.id ? Color.yellow.opacity(0.22) : (chatMatches.contains(entry.id) ? Color.yellow.opacity(0.08) : Color.clear))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            } else {
                                ToolGroupView(entry: entry, sessionId: vm.sessionId, api: app.api)
                                    .id(entry.id)
                                    .background(currentMatchId == entry.id ? Color.yellow.opacity(0.22) : (chatMatches.contains(entry.id) ? Color.yellow.opacity(0.08) : Color.clear))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        ForEach(inlineGenCards) { card in
                            InlineGenCardRow(card: card, onClose: { inlineGenCards.removeAll { $0.id == card.id } })
                        }
                        Color.clear.frame(height: 4).id("bottom")
                            .background(GeometryReader { geo in
                                Color.clear.preference(key: BottomSentinelYKey.self, value: geo.frame(in: .named("chatScroll")).minY)
                            })
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                }
                .coordinateSpace(name: "chatScroll")
                .background(GeometryReader { g in Color.clear.onAppear { scrollViewportH = g.size.height }.onChange(of: g.size.height) { _, h in scrollViewportH = h } })
                .onPreferenceChange(BottomSentinelYKey.self) { y in
                    let at = y <= scrollViewportH + 160
                    if at != nearBottom {
                        nearBottom = at
                        if at {
                            followOutput = true
                            hasUnseenBelow = false
                        } else if userDragging {
                            followOutput = false
                        }
                    }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 5).onChanged { _ in
                    userDragging = true
                    if !nearBottom { followOutput = false }
                }.onEnded { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        userDragging = false
                        if nearBottom { followOutput = true; hasUnseenBelow = false }
                    }
                })
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.items.count) { _, _ in contentGrew(proxy: proxy, animated: true) }
                .onChange(of: vm.entries.count) { _, _ in contentGrew(proxy: proxy, animated: true) }
                .onChange(of: lastLen) { _, _ in contentGrew(proxy: proxy, animated: false) }
                .onChange(of: scrollBottomRequests) { _, _ in
                    followOutput = true
                    hasUnseenBelow = false
                    scrollToBottomNow(proxy: proxy, times: 4)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !nearBottom {
                        Button {
                            followOutput = true
                            hasUnseenBelow = false
                            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                            scrollToBottomNow(proxy: proxy, times: 3)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down")
                                if hasUnseenBelow || vm.isRunning { Text(vm.isRunning ? "Идёт ответ" : "Новые").font(.caption.weight(.semibold)) }
                            }
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .background(Capsule().fill(Brand.card).overlay(Capsule().stroke(Brand.accent.opacity(hasUnseenBelow || vm.isRunning ? 0.8 : 0.35), lineWidth: 1)))
                            .foregroundStyle(hasUnseenBelow || vm.isRunning ? Brand.accent : Color.primary)
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 14).padding(.bottom, 12)
                    }
                }
                .onChange(of: toolSummary) { _, _ in vm.recomputeNow() }
                .onChange(of: chatSearchQuery) { _, _ in updateChatMatches() }
                .onChange(of: chatMatchIdx) { _, idx in
                    if chatMatches.indices.contains(idx) {
                        currentMatchId = chatMatches[idx]
                        withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(currentMatchId, anchor: .center) }
                    }
                }
            }

            if !vm.pending.isEmpty {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(vm.pending) { p in
                            if p.kind == "approval" {
                                ApprovalCardView(item: p) { decision, scope in
                                    Task { await vm.respondApproval(p, decision: decision, sessionScope: scope) }
                                }
                            } else {
                                QuestionCardView(item: p) { answers, dismissed in
                                    Task { await vm.respondQuestion(p, answers: answers, dismissed: dismissed) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .frame(maxHeight: 280)
            }

            composerBar
        }

}

    private var editDialogPresented: Binding<Bool> {
        Binding<Bool>(get: { self.editCandidate != nil }, set: { (v: Bool) in if !v { self.editCandidate = nil } })
    }

    private var undoDialogPresented: Binding<Bool> {
        Binding<Bool>(get: { self.undoCandidate != nil }, set: { (v: Bool) in if !v { self.undoCandidate = nil } })
    }

    private let chatFileTypes: [UTType] = [UTType.item]

    private var chatMenu: some View {
        ChatOptionsMenuView(
            sessionMaxNotify: sessionMaxNotify,
            onSearch: { withAnimation { showChatSearch = true } },
            onToggleNotify: { toggleSessionNotify() },
            onNewTask: { showNewTaskFromChat = true },
            onTakeover: { Task { await vm.runSessionAction("takeover") } },
            onModels: { showModels = true },
            onFiles: { showFileBrowser = true },
            onDiff: { showChanges = true },
            onTasksAgents: { showTasksAgents = true },
            onGit: { showGit = true },
            onGoalTools: { showGoalTools = true },
            onShareText: { shareTranscriptText() },
            onExportMD: { exportMarkdown() },
            onExportPDF: { exportPDF() },
            onCopyTranscript: {
                UIPasteboard.general.string = vm.transcriptMarkdown()
                vm.noticeText = "Переписка скопирована"
            },
            onFork: { Task { if let sid = await vm.forkSession() { app.requestedSessionID = sid } } },
            onContinue: { Task { await vm.runSessionAction("continue") } },
            onCompact: { confirmCompact = true },
            onReconnect: { vm.reconnectNow() },
            onRefreshQueue: { Task { await vm.refreshPending(); await vm.refreshPrompts() } }
        )
        .equatable()
    }

    private var navBaseScreen: some View {
        baseScreen
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        chatMenu
                    }
                }
            }
    }

    private var dialogs1: some View {
        navBaseScreen
            .confirmationDialog("Сжать контекст сессии?", isPresented: $confirmCompact) {
                Button("Сжать контекст") { Task { await vm.runSessionAction("compact") } }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("История будет свёрнута в краткое резюме для экономии контекста модели.")
            }
            .confirmationDialog("Что сделать с этим сообщением?", isPresented: editDialogPresented, titleVisibility: .visible) {
                Button("Вставить в поле ввода") {
                    if let c = editCandidate {
                        let text = c.text
                        let refs = c.attachments
                        Task {
                            let files = await restoreAttachments(refs)
                            draft = text
                            attachments.append(contentsOf: files)
                        }
                    }
                    editCandidate = nil
                }
                Button("Откатить этот ход на сервере и изменить") {
                    if let c = editCandidate {
                        let text = c.text
                        let refs = c.attachments
                        Task {
                            await vm.undoTurn(c.turnId)
                            let files = await restoreAttachments(refs)
                            draft = text
                            attachments.append(contentsOf: files)
                        }
                    }
                    editCandidate = nil
                }
                Button("Отмена", role: .cancel) { editCandidate = nil }
            }
            .confirmationDialog("Откатить этот ход?", isPresented: undoDialogPresented, titleVisibility: .visible) {
                Button("Откатить ход", role: .destructive) {
                    if let c = undoCandidate { Task { await vm.undoTurn(c.turnId) } }
                    undoCandidate = nil
                }
                Button("Отмена", role: .cancel) { undoCandidate = nil }
            } message: {
                Text("Сервер удалит этот ход и последующие из истории сессии.")
            }
    }

    private var sheets1: some View {
        dialogs1
            .sheet(isPresented: $showModels) { ModelPickerSheet().environmentObject(app) }
            .sheet(isPresented: $showSettings) {
                WebSettingsHubView(showsClose: true).environmentObject(app)
            }
            .sheet(isPresented: $showFileBrowser) {
                NavigationStack {
                    FileFolderView(api: app.api, sessionId: vm.sessionId,
                                   workspaceRoot: vm.workspaceRoot.isEmpty ? app.workspaceRoot : vm.workspaceRoot, folderPath: ".")
                }
            }
    }

    private var sheets2: some View {
        sheets1
            .sheet(isPresented: $showChanges) {
                TurnChangesSheet(api: app.api, sessionId: vm.sessionId, turnOptions: vm.recentTurnsForHistory())
            }
            .sheet(isPresented: $showTasksAgents) { TasksAndAgentsSheet(items: vm.items) }
            .sheet(isPresented: $showNewTaskFromChat) { NewTaskSheet(onCreated: { sid in app.requestedSessionID = sid }).environmentObject(app) }
            .sheet(isPresented: $showBashSheet) { BashTasksSheet(items: bashItems) }
            .sheet(isPresented: $showGoalTools) { GoalAndToolsSheet(sessionId: vm.sessionId, api: app.api) }
            .sheet(isPresented: $showGit) { GitProjectSheet(api: app.api, sessionId: vm.sessionId) }
            .sheet(isPresented: $showContextSheet) {
                ContextHealthSheet(sessionId: vm.sessionId, api: app.api,
                                   workspaceRoot: vm.workspaceRoot.isEmpty ? app.workspaceRoot : vm.workspaceRoot,
                                   model: app.selectedModel.isEmpty ? vm.agentModel : app.selectedModel,
                                   permissionMode: app.permissionMode, thinking: app.thinkingLevel,
                                   handoffText: makeHandoffText(), onNewSession: { sid in app.requestedSessionID = sid })
                    .environmentObject(app)
            }
            .sheet(isPresented: $showWebPreview) {
                WebPreviewSheet(onScreenshot: { data in handlePreviewShot(data) })
            }
            .sheet(isPresented: $showStudio) {
                AIShopStudioSheet(onSendMedia: { data, name, mime, auto in
                    handleStudioMedia(data, name: name, mime: mime, autoSend: auto)
                }).environmentObject(app)
            }
    }

    private var life1: some View {
        sheets2
            .onAppear {
                vm.sessionTitle = title
                vm.onLocalNotify = { t, b in LocalNotifier.send(title: t, body: b) }
                vm.start()
                Task {
                    if let d = try? await app.api.request(path: "/sessions/\(vm.sessionId)", timeout: 15) {
                        if let b = d.dict("metadata")["max_notify"] as? Bool { sessionMaxNotify = b }
                    }
                }
                if let initDraft = app.takeInitialDraft(sessionId: vm.sessionId) {
                    draft = initDraft.text
                    if initDraft.autoSend {
                        Task { try? await Task.sleep(nanoseconds: 400_000_000); await submitIfAuto(initDraft.text) }
                    }
                }
            }
            .onDisappear {
                vm.stop()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    if vm.connState != .online { vm.reconnectNow() }
                    pasteTick.toggle()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
                pasteTick.toggle()
            }
    }

    var body: some View {
        life1
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                Task { @MainActor in
                    for it in items { await handlePhoto(it) }
                    photoItems = []
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: chatFileTypes, allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    Task { @MainActor in for u in urls { await handleFile(u) } }
                case .failure(let err):
                    vm.errorText = "Файл не выбран: \(err.localizedDescription)"
                }
            }
    }

    private func handleUserAction(_ action: String, item: ChatItem) {
        switch action {
        case "copy": UIPasteboard.general.string = item.text
        case "edit": editCandidate = item
        case "undo": undoCandidate = item
        case "fork":
            Task {
                if let newSid = try? await app.api.forkSessionAt(sessionId: vm.sessionId, turnIndex: vm.turnIndex(for: item), title: nil) {
                    app.requestedSessionID = newSid
                } else {
                    vm.errorText = "Не удалось создать ответвление от этого сообщения"
                }
            }
        case "retry":
            let txt = item.text.isEmpty ? "Повтори предыдущее действие" : item.text
            let refs = item.attachments
            requestScrollToBottom()
            Task {
                let files = await restoreAttachments(refs)
                await vm.send(text: txt, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: files, maxNotify: app.maxNotifyEnabled, steer: vm.isRunning)
            }
        default: break
        }
    }

    private func submitIfAuto(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft = ""
        requestScrollToBottom()
        await vm.send(text: trimmed, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: [], maxNotify: app.maxNotifyEnabled, steer: vm.isRunning)
    }

    private var modelLabel: String {
        let m = app.selectedModel.isEmpty ? vm.agentModel : app.selectedModel
        if m.isEmpty { return tr("Модель", "Model") }
        if let found = app.models.first(where: { $0.alias == m }) { return found.display }
        return m.components(separatedBy: "/").last ?? m
    }

    private var permShortLabel: String {
        switch app.permissionMode {
        case "manual": return "Разрешения: спрашивать"
        case "yolo": return "Разрешения: yolo"
        case "auto": return "Режим: авто"
        default: return "Режим: сессии"
        }
    }

    private var statusStrip: some View {
        HStack(spacing: 6) {
            Circle().fill(!vm.pending.isEmpty ? Color.orange : (vm.isRunning ? Brand.cyan : Brand.accent)).frame(width: 7, height: 7)
            Text(!vm.pending.isEmpty ? "Ждёт твоего ответа" : (vm.isRunning ? tr("Агент работает…", "Agent working…") : tr("Готово", "Ready")))
                .font(.caption2.weight(.medium))
            Spacer()
            if !vm.promptExtras.disabledTools.isEmpty || vm.promptExtras.swarmMode || !vm.promptExtras.goalObjective.isEmpty || !vm.promptExtras.goalControl.isEmpty {
                Button { showGoalTools = true } label: {
                    Label("Цель/рой", systemImage: "target").font(.caption2).foregroundStyle(Brand.mint)
                }
            }
            if vm.contextMax > 0 {
                let pct = Int(Double(vm.contextTokens) / Double(max(1, vm.contextMax)) * 100)
                Button { showContextSheet = true } label: {
                    HStack(spacing: 2) {
                        Text("Контекст \(pct)%")
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                    }
                    .font(.caption2.weight(.medium)).foregroundStyle(Brand.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(Color.secondary.opacity(0.06))
    }

    private var canSend: Bool {
        !hasPendingUploads && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private func handlePreviewShot(_ data: Data) {
        Task { await uploadBytes(data, name: "preview-\(Int(Date().timeIntervalSince1970)).jpg", mime: "image/jpeg") }
    }

    private func handleStudioMedia(_ data: Data, name: String, mime: String, autoSend: Bool) {
        if autoSend {
            let caption = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            draft = ""
            inputFocused = false
            Task {
                do {
                    let up = try await app.api.uploadFile(data: data, filename: name, mimeType: mime, onProgress: nil)
                    requestScrollToBottom()
                    let text = caption.isEmpty ? "Смотри результат из AI-студии — проверь и при необходимости используй в проекте." : caption
                    await vm.send(text: text, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: [up], maxNotify: app.maxNotifyEnabled, steer: vm.isRunning)
                } catch {
                    vm.errorText = "Не удалось вставить файл в чат: \(error.localizedDescription)"
                }
            }
        } else {
            Task { await uploadBytes(data, name: name, mime: mime) }
        }
    }

    private func restoreAttachments(_ refs: [MediaRef]) async -> [UploadedFile] {
        var out: [UploadedFile] = []
        for r in refs where !r.fileId.isEmpty {
            if let res = try? await app.api.sessionMediaData(sessionId: vm.sessionId, fileId: r.fileId) {
                let data = res.0
                let mime = r.isImage ? (res.1.isEmpty ? "image/png" : res.1) : (res.1.isEmpty ? "application/octet-stream" : res.1)
                out.append(UploadedFile(id: r.fileId, name: r.name, mimeType: mime, size: data.count, localData: r.isImage ? data : Data(), isImage: r.isImage))
            }
        }
        return out
    }

    private func toggleSessionNotify() {
        let next = !sessionMaxNotify
        sessionMaxNotify = next
        Task {
            await app.api.tagSessionIOS(sessionId: vm.sessionId, maxNotify: next)
            vm.noticeText = next ? "Уведомления MAX включены для этого чата" : "Уведомления MAX выключены для этого чата"
        }
    }

    private func looksLikeVisualGen(_ raw: String) -> Bool {
        let t = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let verbs = ["сгенерируй", "сгенерировать", "нарисуй", "создай лого", "сделай лого"]
        let nouns = ["лого", "логотип", "картинк", "изображени", "иллюстрац", "постер", "обложк", "баннер", "аватар", "иконк"]
        if verbs.contains(where: { t.contains($0) }) && nouns.contains(where: { t.contains($0) }) { return true }
        if (t.contains("сгенерируй") || t.contains("создай видео")) && (t.contains("видео") || t.contains("ролик")) { return true }
        return false
    }

    private func runInlineGen(_ rawPrompt: String) async {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        let isVideo = prompt.lowercased().contains("видео") || prompt.lowercased().contains("ролик")
        let cardId = UUID().uuidString
        inlineGenCards.append(InlineGenCard(id: cardId, prompt: prompt, status: "running", detail: isVideo ? "Запуск видео на сервере (обычно 2–8 минут)…" : "Картинка генерируется на сервере (обычно до 1–2 минут)…"))
        requestScrollToBottom()
        func updateCard(_ st: String, _ detail: String) {
            if let i = inlineGenCards.firstIndex(where: { $0.id == cardId }) {
                inlineGenCards[i].status = st
                inlineGenCards[i].detail = detail
            }
        }
        do {
            let jobId: String
            if isVideo {
                jobId = try await app.api.aiGenerateVideo(prompt: prompt, model: "kling-video-v3", duration: 5, aspect: "16:9")
            } else {
                jobId = try await app.api.aiGenerateImage(prompt: prompt, quality: "medium")
            }
            let maxTries = isVideo ? 300 : 120
            var elapsed = 0
            var doneJob: StudioJobVM? = nil
            for _ in 0..<maxTries {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                elapsed += 3
                let jobs = try await app.api.aiJobs()
                let match = jobs.first(where: { $0.rawId == jobId }) ?? jobs.first(where: { $0.kind != "transcribe" && $0.prompt == prompt })
                if let m = match {
                    if m.status == "done" { doneJob = m; break }
                    if m.status == "error" { throw ClientError(message: m.error.isEmpty ? "Ошибка генерации" : m.error) }
                }
                updateCard("running", isVideo ? "Видео рендерится… уже \(elapsed) с — можно продолжать работу в чате" : "Генерация идёт… прошло \(elapsed) с")
            }
            guard let job = doneJob else {
                throw ClientError(message: "Генерация заняла слишком много времени — результат можно посмотреть во вкладке «Студия»")
            }
            let ext = job.kind == "video" ? "mp4" : "png"
            let mime = job.kind == "video" ? "video/mp4" : "image/png"
            updateCard("running", "Готово! Вставляю результат в этот чат…")
            let data = try await app.api.downloadStudioFile(id: job.rawId, ext: ext)
            let up = try await app.api.uploadFile(data: data, filename: "studio-\(job.rawId).\(ext)", mimeType: mime, onProgress: nil)
            inlineGenCards.removeAll { $0.id == cardId }
            requestScrollToBottom()
            await vm.send(text: "Сгенерировано в чате: \(prompt)", model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: [up], maxNotify: app.maxNotifyEnabled, steer: false)
        } catch {
            updateCard("error", "Ошибка: \(error.localizedDescription) (можно повторить или открыть вкладку «Студия»)")
        }
    }

    private func makeHandoffText() -> String {
        var lines: [String] = []
        let root = vm.workspaceRoot.isEmpty ? app.workspaceRoot : vm.workspaceRoot
        lines.append("Рабочая папка проекта: \(root)")
        for item in vm.items.suffix(50) {
            let t = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.kind == .user && !t.isEmpty { lines.append("Запрос пользователя: \(String(t.prefix(700)))") }
        }
        var files: [String] = []
        for item in vm.items where item.kind == .tool {
            let n = item.toolName.lowercased()
            if n.contains("edit") || n.contains("write") {
                if let p = (item.inputDict["path"] as? String ?? item.inputDict["file_path"] as? String), !p.isEmpty && !files.contains(p) { files.append(p) }
            }
        }
        if !files.isEmpty { lines.append("Изменённые за сессию файлы: " + files.suffix(25).joined(separator: ", ")) }
        if let lastA = vm.items.reversed().first(where: { $0.kind == .assistant && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            lines.append("Последний ответ агента:\n" + String(lastA.text.prefix(2400)))
        }
        return String(lines.joined(separator: "\n\n").prefix(6500))
    }

    private func requestScrollToBottom() {
        followOutput = true
        hasUnseenBelow = false
        scrollBottomRequests += 1
    }

    private func contentGrew(proxy: ScrollViewProxy, animated: Bool) {
        if !didInitialScroll {
            guard !vm.items.isEmpty else { return }
            didInitialScroll = true
            followOutput = true
            proxy.scrollTo("bottom", anchor: .bottom)
            scrollToBottomNow(proxy: proxy, times: 4)
            return
        }
        if followOutput {
            if userDragging { return }
            if animated || Date().timeIntervalSince(lastAutoScroll) > 0.22 {
                lastAutoScroll = Date()
                if animated {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                } else {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        } else {
            hasUnseenBelow = true
        }
    }

    private func scrollToBottomNow(proxy: ScrollViewProxy, times: Int) {
        proxy.scrollTo("bottom", anchor: .bottom)
        Task { @MainActor in
            var delayNs: UInt64 = 80_000_000
            for _ in 0..<max(0, times - 1) {
                try? await Task.sleep(nanoseconds: delayNs)
                proxy.scrollTo("bottom", anchor: .bottom)
                delayNs = delayNs * 2
            }
        }
    }

    private func submit(steer: Bool) {
        guard canSend else { return }
        let text = draft
        let files = attachments
        draft = ""
        attachments = []
        inputFocused = false
        requestScrollToBottom()
        if !steer, files.isEmpty, app.inChatGenEnabled, looksLikeVisualGen(text) {
            Task { await runInlineGen(text) }
            return
        }
        Task {
            await vm.send(text: text, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: files, maxNotify: app.maxNotifyEnabled, steer: steer)
        }
    }

    private var bashItems: [ChatItem] {
        vm.items.filter { $0.kind == .tool && ($0.toolName.lowercased().contains("bash") || $0.toolName.lowercased().contains("shell")) }
    }

    private var bashIsRunning: Bool { bashItems.contains(where: { $0.isRunning }) }

    private var todoProgress: (Int, Int) {
        for item in vm.items.reversed() where item.kind == .tool && item.toolName.lowercased().contains("todo") {
            if let arr = item.inputDict["todos"] as? [[String: Any]] ?? item.inputDict["items"] as? [[String: Any]] {
                let done = arr.filter {
                    let s = ($0.s("status")).lowercased()
                    return s == "completed" || s == "done"
                }.count
                return (done, arr.count)
            }
        }
        return (0, 0)
    }

    @ViewBuilder
    private var mentionSuggestionBar: some View {
        if !mentionItems.isEmpty, mentionQuery != nil {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(mentionItems.prefix(8).enumerated()), id: \.offset) { _, item in
                    Button { pickMention(item.path) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.isDir ? "folder.fill" : "doc.text").font(.caption2).foregroundStyle(Brand.accent).frame(width: 16)
                            Text(item.name).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                            Text(item.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                    }.buttonStyle(.plain)
                }
            }
            .background(Color(UIColor.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 8)
        }
    }

    private func updateMentionQuery() {
        let s = draft
        var activeQ: String? = nil
        if let atIdx = s.lastIndex(of: "@") {
            let beforeOK = atIdx == s.startIndex || s[s.index(before: atIdx)].isWhitespace
            let tail = String(s[s.index(after: atIdx)...])
            if beforeOK && !tail.contains(where: { $0.isWhitespace }) { activeQ = tail }
        }
        mentionQuery = activeQ
        mentionTask?.cancel()
        guard let q = activeQ else { mentionItems = []; return }
        mentionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
            if let found = try? await app.api.fsSuggestFiles(sessionId: vm.sessionId, query: q) {
                if !Task.isCancelled && mentionQuery == q { mentionItems = found }
            }
        }
    }

    private func pickMention(_ path: String) {
        mentionTask?.cancel()
        if let atIdx = draft.lastIndex(of: "@") {
            draft = String(draft[..<atIdx]) + "@" + path + " "
        }
        mentionItems = []
        mentionQuery = nil
    }

    private var chatSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
            TextField(tr("Найти в чате…", "Find in chat…"), text: $chatSearchQuery)
                .font(.caption).autocorrectionDisabled()
            Text(chatMatches.isEmpty ? "0/0" : "\(chatMatchIdx + 1)/\(chatMatches.count)")
                .font(.caption2).foregroundStyle(.secondary).frame(minWidth: 36)
            Button {
                guard !chatMatches.isEmpty else { return }
                chatMatchIdx = (chatMatchIdx - 1 + chatMatches.count) % chatMatches.count
            } label: { Image(systemName: "chevron.up").font(.caption) }.disabled(chatMatches.isEmpty)
            Button {
                guard !chatMatches.isEmpty else { return }
                chatMatchIdx = (chatMatchIdx + 1) % chatMatches.count
            } label: { Image(systemName: "chevron.down").font(.caption) }.disabled(chatMatches.isEmpty)
            Button {
                showChatSearch = false; chatSearchQuery = ""; chatMatches = []; currentMatchId = nil
            } label: { Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary) }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color(UIColor.secondarySystemBackground))
    }

    private func updateChatMatches() {
        let q = chatSearchQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { chatMatches = []; currentMatchId = nil; return }
        var ids: [String] = []
        for it in vm.items where it.kind == .user || it.kind == .assistant || it.kind == .tool {
            let hay = (it.text + "\n" + it.output).lowercased()
            guard hay.contains(q.lowercased()) else { continue }
            let eid = vm.entries.first(where: { $0.single?.id == it.id || $0.group.contains(where: { $0.id == it.id }) })?.id ?? it.id
            if !ids.contains(eid) { ids.append(eid) }
        }
        chatMatches = ids
        chatMatchIdx = 0
        currentMatchId = ids.first
    }

    private var cleanModelLabel: String {
        let raw = modelLabel
        if let range = raw.range(of: "·") {
            let tail = String(raw[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { return tail }
        }
        return raw.components(separatedBy: "/").last ?? raw
    }

    private var cardBg: some View {
        Color(hex: ThemePresets.find(themePreset).card)
    }

    private var plusMenu: some View {
        PlusOptionsMenuView(
            planMode: app.planMode,
            swarmMode: vm.promptExtras.swarmMode,
            inChatGen: app.inChatGenEnabled,
            onFiles: { showFileImporter = true },
            onPhotos: { showPhotoLibrary = true },
            onGoal: { showGoalTools = true },
            onTogglePlan: { app.planMode.toggle() },
            onToggleSwarm: {
                vm.promptExtras.swarmMode.toggle()
                vm.promptExtras.save(sessionId: vm.sessionId)
            },
            onToggleGen: { app.inChatGenEnabled.toggle() }
        )
        .equatable()
    }

    private var statusPillsRow: some View {
            HStack(spacing: 8) {
                Button { showBashSheet = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "terminal").font(.system(size: 13))
                        Text("Bash").font(.system(size: 13, weight: .medium))
                        ZStack {
                            if bashIsRunning { ProgressView().scaleEffect(0.45) }
                        }
                        .frame(width: 12, height: 12)
                    }
                    .foregroundStyle(.primary).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.plain)
                Button { showTasksAgents = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet.rectangle").font(.system(size: 12))
                        Text("Progress \(todoProgress.0)/\(todoProgress.1)").font(.system(size: 13, weight: .medium)).monospacedDigit()
                    }
                    .foregroundStyle(.primary).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 16)
    }

    private var composerCardBody: some View {
        VStack(spacing: 10) {
                if !attachments.isEmpty || !activeUploads.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(attachments.enumerated()), id: \.offset) { idx, att in
                                ZStack(alignment: .topTrailing) {
                                    ZStack(alignment: .bottomTrailing) {
                                        if att.isImage, let ui = UIImage(data: att.localData) {
                                            Image(uiImage: ui).resizable().scaledToFill()
                                                .frame(width: 62, height: 62)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        } else {
                                            RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.18))
                                                .frame(width: 62, height: 62)
                                                .overlay(Image(systemName: "doc.fill").font(.caption).foregroundStyle(Brand.cyan))
                                        }
                                        Text("\(idx + 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                            .background(Color.black.opacity(0.75))
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                            .padding(3)
                                    }
                                    Button { attachments.remove(at: idx) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                                            .foregroundStyle(.white, Color.black.opacity(0.7))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                                .padding(.top, 4).padding(.trailing, 4)
                            }
                            ForEach(activeUploads) { job in
                                VStack(spacing: 5) {
                                    ProgressView(value: job.progress).frame(width: 60)
                                    Text("\(Int(job.progress * 100))%").font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                .frame(width: 62, height: 62)
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(height: 74)
                    .padding(.top, 4)
                }

                HStack(alignment: .top) {
                    TextField(tr("Введите сообщение…", "Type a message…"), text: $draft, axis: .vertical)
                        .lineLimit(8)
                        .font(.system(size: 16.5 * fontScale))
                        .lineSpacing(4)
                        .focused($inputFocused)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 12)
                        .scrollContentBackground(.hidden)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 56, maxHeight: 200, alignment: .topLeading)
                .padding(.horizontal, 12)

                HStack(spacing: 10) {
                    plusMenu
                    if app.planMode {
                        Button { app.planMode = false } label: {
                            Text(tr("План", "Plan")).font(.system(size: 10, weight: .medium)).foregroundStyle(Brand.mint)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(Brand.mint.opacity(0.14)).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }

                    if inputFocused {
                        Button { inputFocused = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .font(.system(size: 18)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button { showModels = true } label: {
                        HStack(spacing: 4) {
                            Text(cleanModelLabel)
                                .font(.system(size: 14.5 * fontScale))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 2)

                    if vm.isRunning {
                        if sendWhileRunning == "steer" {
                            Button { submit(steer: false) } label: {
                                Image(systemName: "tray.and.arrow.up.fill").font(.system(size: 19)).foregroundStyle(canSend ? Brand.cyan : Color.secondary)
                            }
                            .buttonStyle(.plain).disabled(!canSend)
                        } else {
                            Button { submit(steer: true) } label: {
                                Image(systemName: "bolt.circle.fill").font(.system(size: 22)).foregroundStyle(canSend ? Brand.mint : Color.secondary)
                            }
                            .buttonStyle(.plain).disabled(!canSend)
                        }
                        Button { submit(steer: sendWhileRunning == "steer") } label: {
                            ZStack {
                                Circle().fill(canSend ? Color.white : Color.secondary.opacity(0.25)).frame(width: 36, height: 36)
                                Image(systemName: sendWhileRunning == "steer" ? "bolt.fill" : "arrow.up")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(canSend ? Color.black : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain).disabled(!canSend)
                        Button { vm.abort() } label: {
                            Image(systemName: "stop.circle.fill").font(.system(size: 28)).foregroundStyle(Color.red.opacity(0.9))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { submit(steer: false) } label: {
                            ZStack {
                                Circle()
                                    .fill(canSend ? Color.white : Color.secondary.opacity(0.25))
                                    .frame(width: 36, height: 36)
                                if hasPendingUploads {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(canSend ? Color.black : Color.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain).disabled(!canSend)
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 10).padding(.top, 2)
        }
        .background(cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 14)
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            slashMenu
            mentionSuggestionBar
            queueBar
            statusPillsRow
            composerCardBody
        }
        .padding(.top, 4).padding(.bottom, 10)
        .background(Color(UIColor.systemBackground))
        .photosPicker(isPresented: $showPhotoLibrary, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: draft) { _, _ in updateMentionQuery() }
        .onDisappear { mentionTask?.cancel() }
    }

    private var localSlashCommands: [(String, String)] {
        [
            ("/compact", "Сжать контекст диалога"),
            ("/continue", "Продолжить последний ответ"),
            ("/undo", "Откатить последний ход на сервере"),
            ("/fork", "Создать копию (fork) этой сессии"),
            ("/btw", "Открыть побочный вопрос (btw)")
        ]
    }

    @ViewBuilder
    private var slashMenu: some View {
        if draft.hasPrefix("/") {
            let lower = draft.lowercased()
            let cmds = localSlashCommands.filter { lower.count <= 1 || $0.0.hasPrefix(lower.components(separatedBy: " ").first ?? lower) }
            let sks = vm.skills.filter { s in
                let q = lower.dropFirst().components(separatedBy: " ").first ?? ""
                return q.isEmpty || s.name.lowercased().contains(q)
            }.prefix(12)
            if !cmds.isEmpty || !sks.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(cmds, id: \.0) { c in
                            Button { runLocalSlash(c.0) } label: {
                                HStack {
                                    Text(c.0).font(.caption.weight(.bold)).foregroundStyle(Brand.mint)
                                    Text(c.1).font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(Array(sks), id: \.name) { sk in
                            Button { runSkillSlash(sk.name) } label: {
                                HStack {
                                    Text("/" + sk.name).font(.caption.weight(.semibold)).foregroundStyle(Brand.cyan).lineLimit(1)
                                    Text(sk.description).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 170)
                .background(Color.secondary.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    @ViewBuilder
    private var queueBar: some View {
        if !vm.queuedPrompts.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Очередь сообщений (\(vm.queuedPrompts.count))").font(.caption2.weight(.semibold)).foregroundStyle(Brand.cyan)
                    Spacer()
                    Button("Внедрить все") { Task { await vm.steerQueued(vm.queuedPrompts.map { $0.id }) } }
                        .font(.caption2)
                }
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(vm.queuedPrompts) { q in
                            HStack {
                                Text(q.text.isEmpty ? "Вложение" : q.text).font(.caption2).lineLimit(2)
                                Spacer()
                                Button("Steer") { Task { await vm.steerQueued([q.id]) } }.font(.caption2)
                                Button { Task { await vm.cancelQueuedPrompt(q.id) } } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }.buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.secondary.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                .frame(maxHeight: 110)
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func runLocalSlash(_ cmd: String) {
        draft = ""
        switch cmd {
        case "/compact": confirmCompact = true
        case "/continue": Task { await vm.runSessionAction("continue") }
        case "/undo":
            if let lastUser = vm.items.last(where: { $0.kind == .user }) { Task { await vm.undoTurn(lastUser.turnId) } }
            else { vm.errorText = "В чате нет ходов для отката" }
        case "/fork": Task { if let sid = await vm.forkSession() { app.requestedSessionID = sid } }
        case "/btw": Task { await vm.runSessionAction("btw") }
        default: break
        }
    }

    private func runSkillSlash(_ name: String) {
        let parts = draft.dropFirst().split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let args = parts.count > 1 ? String(parts[1]) : ""
        draft = ""
        Task {
            do {
                try await app.api.activateSkill(sessionId: vm.sessionId, name: name, args: args)
                vm.noticeText = "Навык \(name) активирован"
            } catch {
                vm.errorText = "Навык \(name): \(error.localizedDescription)"
            }
        }
    }

    private func chipLabel(text: String, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).font(.caption2)
            Text(text).font(.caption).lineLimit(1)
        }
        .foregroundStyle(Color.secondary)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Color.secondary.opacity(0.10)).clipShape(Capsule())
    }

    private func pasteImageFromClipboard() {
        guard let img = UIPasteboard.general.image, let data = img.jpegData(compressionQuality: 0.85) else { return }
        Task { await uploadBytes(data, name: "clipboard-\(Int(Date().timeIntervalSince1970)).jpg", mime: "image/jpeg") }
    }

    private func uploadBytes(_ data: Data, name: String, mime: String) async {
        let jobId = UUID()
        activeUploads.append(UploadJob(id: jobId, name: name, progress: 0))
        do {
            let uploaded = try await app.api.uploadFile(data: data, filename: name, mimeType: mime) { ratio in
                Task { @MainActor [jobId] in
                    if let idx = self.activeUploads.firstIndex(where: { $0.id == jobId }) {
                        self.activeUploads[idx].progress = ratio
                    }
                }
            }
            attachments.append(uploaded)
            activeUploads.removeAll { $0.id == jobId }
        } catch {
            activeUploads.removeAll { $0.id == jobId }
            vm.errorText = "Не удалось загрузить \(name): \(error.localizedDescription)"
            DiagLog.add("upload attachment ошибка: \(error.localizedDescription)")
        }
    }

    private func handlePhoto(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            vm.errorText = "Не удалось прочитать фото из галереи"
            return
        }
        guard let jpeg = makeJPEG(from: raw) else {
            vm.errorText = "Формат фото не поддерживается"
            return
        }
        let name = "photo-\(Int(Date().timeIntervalSince1970))-\(Int.random(in: 100...999)).jpg"
        await uploadBytes(jpeg, name: name, mime: "image/jpeg")
    }

    private func makeJPEG(from data: Data) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 1600
        let side = max(img.size.width, img.size.height)
        if side <= maxSide { return img.jpegData(compressionQuality: 0.85) }
        let ratio = maxSide / side
        let newSize = CGSize(width: (img.size.width * ratio).rounded(), height: (img.size.height * ratio).rounded())
        let scaled = UIGraphicsImageRenderer(size: newSize).image { _ in img.draw(in: CGRect(origin: .zero, size: newSize)) }
        return scaled.jpegData(compressionQuality: 0.85)
    }

    private func handleFile(_ url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if data.count > 50 * 1024 * 1024 {
                vm.errorText = "Файл больше 50 МБ — выберите файл поменьше"
                return
            }
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            await uploadBytes(data, name: url.lastPathComponent, mime: mime)
        } catch {
            vm.errorText = "Не удалось открыть файл: \(error.localizedDescription)"
        }
    }

    private func exportMarkdown() {
        guard let u = ChatExporter.makeMarkdownFile(title: title, text: vm.transcriptMarkdown()) else { return }
        SharePresenter.present([u])
    }

    private func exportPDF() {
        guard let u = ChatExporter.makePDFFile(title: title, text: vm.transcriptMarkdown()) else { return }
        SharePresenter.present([u])
    }

    private func shareTranscriptText() {
        guard let u = ChatExporter.makeMarkdownFile(title: title, text: vm.transcriptMarkdown()) else { return }
        SharePresenter.present([u])
    }
}


struct BashTasksSheet: View {
    let items: [ChatItem]
    @Environment(\.dismiss) private var dismiss
    @State private var openIds: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty {
                    Text("В этой сессии пока нет выполненных команд Bash. Как только агент запустит команду, она появится здесь.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(items.reversed()) { it in
                    VStack(alignment: .leading, spacing: 5) {
                        Button {
                            if openIds.contains(it.id) { openIds.remove(it.id) } else { openIds.insert(it.id) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: it.isError ? "xmark.circle.fill" : (it.isRunning ? "gearshape.2" : "terminal"))
                                    .foregroundStyle(it.isError ? Color.red : (it.isRunning ? Brand.accent : Brand.cyan))
                                Text(it.toolPreview.isEmpty ? "Команда" : it.toolPreview)
                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(.primary).lineLimit(3)
                                Spacer()
                                Image(systemName: openIds.contains(it.id) ? "chevron.down" : "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                        if openIds.contains(it.id) {
                            Text(it.output.isEmpty ? "Вывода пока нет" : it.output)
                                .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Brand.codeBg).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .navigationTitle("Bash · команды сессии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
        }
    }
}


private struct ChatOptionsMenuView: View, Equatable {
    let sessionMaxNotify: Bool
    let onSearch: () -> Void
    let onToggleNotify: () -> Void
    let onNewTask: () -> Void
    let onTakeover: () -> Void
    let onModels: () -> Void
    let onFiles: () -> Void
    let onDiff: () -> Void
    let onTasksAgents: () -> Void
    let onGit: () -> Void
    let onGoalTools: () -> Void
    let onShareText: () -> Void
    let onExportMD: () -> Void
    let onExportPDF: () -> Void
    let onCopyTranscript: () -> Void
    let onFork: () -> Void
    let onContinue: () -> Void
    let onCompact: () -> Void
    let onReconnect: () -> Void
    let onRefreshQueue: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sessionMaxNotify == rhs.sessionMaxNotify
    }

    var body: some View {
        Menu {
            Button(action: onSearch) { Label(tr("Поиск в чате", "Find in chat"), systemImage: "magnifyingglass") }
            Button(action: onToggleNotify) { Label(sessionMaxNotify ? "MAX-уведомления чата: вкл" : "MAX-уведомления чата: выкл", systemImage: sessionMaxNotify ? "bell.badge" : "bell.slash") }
            Divider()
            Button(action: onNewTask) { Label(tr("Новая задача (ветка / среда)", "New task (branch / env)"), systemImage: "plus.bubble") }
            Button(action: onTakeover) { Label(tr("Подхватить живую сессию", "Take over session"), systemImage: "hand.raised") }
            Button(action: onModels) { Label("Выбрать модель", systemImage: "sparkles") }
            Button(action: onFiles) { Label("Файлы проекта", systemImage: "folder") }
            Button(action: onDiff) { Label("Изменения файлов (diff)", systemImage: "plus.forwardslash.minus") }
            Button(action: onTasksAgents) { Label("План задач и подагенты", systemImage: "checklist") }
            Button(action: onGit) { Label("Git и diff рабочей папки", systemImage: "arrow.triangle.branch") }
            Button(action: onGoalTools) { Label("Цель, рой и инструменты", systemImage: "target") }
            Divider()
            Button(action: onShareText) { Label("Поделиться чатом (текст)", systemImage: "square.and.arrow.up") }
            Button(action: onExportMD) { Label("Экспорт в файл .md", systemImage: "doc.text") }
            Button(action: onExportPDF) { Label("Экспорт в PDF", systemImage: "doc.richtext") }
            Button(action: onCopyTranscript) { Label("Копировать всю переписку", systemImage: "doc.on.doc") }
            Divider()
            Button(action: onFork) { Label("Создать копию сессии (fork)", systemImage: "arrow.branch") }
            Button(action: onContinue) { Label("Продолжить ответ", systemImage: "play.fill") }
            Button(action: onCompact) { Label("Сжать контекст", systemImage: "arrow.down.right.and.arrow.up.left") }
            Divider()
            Button(action: onReconnect) { Label("Переподключиться", systemImage: "arrow.clockwise") }
            Button(action: onRefreshQueue) { Label("Обновить разрешения и очередь", systemImage: "hand.raised") }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .transaction { $0.animation = nil }
    }
}

private struct PlusOptionsMenuView: View, Equatable {
    let planMode: Bool
    let swarmMode: Bool
    let inChatGen: Bool
    let onFiles: () -> Void
    let onPhotos: () -> Void
    let onGoal: () -> Void
    let onTogglePlan: () -> Void
    let onToggleSwarm: () -> Void
    let onToggleGen: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.planMode == rhs.planMode && lhs.swarmMode == rhs.swarmMode && lhs.inChatGen == rhs.inChatGen
    }

    var body: some View {
        Menu {
            Button(action: onFiles) { Label(tr("Файлы", "Files"), systemImage: "paperclip") }
            Button(action: onPhotos) { Label(tr("Фото из галереи", "Photos"), systemImage: "photo.on.rectangle") }
            Divider()
            Button(action: onTogglePlan) {
                Label(planMode ? tr("Выключить план", "Turn plan off") : tr("Включить план", "Turn plan on"), systemImage: planMode ? "checkmark" : "pencil.line")
            }
            Button(action: onToggleSwarm) {
                Label(swarmMode ? tr("Выключить рой", "Turn swarm off") : tr("Рой субагентов", "Swarm mode"), systemImage: swarmMode ? "checkmark" : "point.3.connected.trianglepath.dotted")
            }
            Button(action: onGoal) { Label(tr("Цель (Goal)", "Goal"), systemImage: "target") }
            Divider()
            Button(action: onToggleGen) {
                Label("Генерировать прямо в чате по запросу", systemImage: inChatGen ? "checkmark.circle.fill" : "circle")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .transaction { $0.animation = nil }
    }
}

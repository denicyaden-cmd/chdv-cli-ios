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
    @State private var bottomY: CGFloat = 10_000
    @State private var initialScrollKick = 0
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
    @State private var showPlusSheet = false
    @State private var showCamera = false
    @State private var showChatOptions = false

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
            if vm.connState != .online && !vm.suppressConnBanner {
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
                        if let live = vm.liveStatusText, vm.isRunning || vm.compacting || !vm.pending.isEmpty {
                            HStack(spacing: 8) {
                                if vm.compacting {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    ProgressView().scaleEffect(0.75)
                                }
                                Text(live).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .id("live-status")
                        }
                        Color.clear.frame(height: 4).id("bottom")
                            .background(GeometryReader { geo in
                                Color.clear.preference(key: BottomSentinelYKey.self, value: geo.frame(in: .named("chatScroll")).minY)
                            })
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .textSelection(.enabled)
                }
                .coordinateSpace(name: "chatScroll")
                .defaultScrollAnchor(.bottom)
                .background(GeometryReader { g in Color.clear.onAppear { scrollViewportH = g.size.height }.onChange(of: g.size.height) { _, h in scrollViewportH = h } })
                .onPreferenceChange(BottomSentinelYKey.self) { y in
                    bottomY = y
                    guard y < 9000 else { return }
                    let at = y <= scrollViewportH + 160
                    if at != nearBottom {
                        nearBottom = at
                        if at {
                            followOutput = true
                            hasUnseenBelow = false
                        } else if didInitialScroll {
                            if userDragging {
                                // Пользователь сам ушёл читать выше — не дёргаем его вниз
                                followOutput = false
                            } else if followOutput && Date().timeIntervalSince(lastAutoScroll) > 0.35 {
                                // Не транзиент программной прокрутки — реально не догнали низ
                                followOutput = false
                            }
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { _ in
                            if !userDragging {
                                userDragging = true
                                followOutput = false
                            }
                        }
                        .onEnded { _ in
                            userDragging = false
                            if bottomY <= scrollViewportH + 160 {
                                followOutput = true
                                nearBottom = true
                                hasUnseenBelow = false
                            } else {
                                hasUnseenBelow = true
                            }
                        }
                )
                .onChange(of: vm.items.count) { old, new in
                    if old == 0 && new > 0 { didInitialScroll = false }
                    contentGrew(proxy: proxy, animated: true)
                }
                .onChange(of: vm.entries.count) { _, _ in contentGrew(proxy: proxy, animated: true) }
                .onChange(of: lastLen) { _, _ in contentGrew(proxy: proxy, animated: false) }
                .onChange(of: scrollBottomRequests) { _, _ in
                    followOutput = true
                    hasUnseenBelow = false
                    scrollToBottomNow(proxy: proxy, times: 4)
                }
                .onChange(of: initialScrollKick) { _, _ in
                    scrollToBottomNow(proxy: proxy, times: 8)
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
        Button { showChatOptions = true } label: {
            Image(systemName: "ellipsis.circle").frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
    }

    private var chatOptionsSheet: some View {
        ChatOptionsSheet(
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
            .sheet(isPresented: $showChatOptions) { chatOptionsSheet }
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
            .sheet(isPresented: $showPlusSheet) {
                ChatPlusSheet(
                    permissionMode: $app.permissionMode,
                    planMode: $app.planMode,
                    swarmMode: Binding(get: { vm.promptExtras.swarmMode }, set: { v in
                        vm.promptExtras.swarmMode = v
                        vm.promptExtras.save(sessionId: vm.sessionId)
                    }),
                    inChatGen: $app.inChatGenEnabled,
                    onCamera: { showCamera = true },
                    onPhotos: { showPhotoLibrary = true },
                    onFiles: { showFileImporter = true },
                    onGoal: { showGoalTools = true }
                ).environmentObject(app)
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    if let data = image.jpegData(compressionQuality: 0.85) {
                        Task { await uploadBytes(data, name: "camera-\(Int(Date().timeIntervalSince1970)).jpg", mime: "image/jpeg") }
                    }
                }
                .ignoresSafeArea()
            }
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
                SessionReadTracker.markViewed(vm.sessionId)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    if !didInitialScroll, !vm.items.isEmpty {
                        didInitialScroll = true
                        followOutput = true
                        nearBottom = true
                        hasUnseenBelow = false
                        initialScrollKick += 1
                    }
                }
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
                SessionReadTracker.markViewed(vm.sessionId)
                NotificationCenter.default.post(name: .chdvSessionsRefresh, object: nil)
                vm.stop()
            }
            .onChange(of: vm.items.count) { _, _ in
                if !vm.isRunning { SessionReadTracker.markViewed(vm.sessionId) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .chdvMediaViewerOpened)) { _ in
                vm.suppressConnBanner = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .chdvMediaViewerClosed)) { _ in
                vm.suppressConnBanner = true
                vm.onForeground()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    vm.onForeground()
                    pasteTick.toggle()
                    if !vm.isRunning { SessionReadTracker.markViewed(vm.sessionId) }
                }
            }
            .onChange(of: vm.isRunning) { _, running in
                if !running { SessionReadTracker.markViewed(vm.sessionId) }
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
            Circle().fill(!vm.pending.isEmpty ? Color.orange : (vm.isRunning || vm.compacting ? Brand.cyan : Brand.accent)).frame(width: 7, height: 7)
            Text(vm.liveStatusText ?? tr("Готово", "Ready"))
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
                    HStack(spacing: 4) {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.14), lineWidth: 2.5)
                            Circle()
                                .trim(from: 0, to: min(1, max(0.02, Double(pct) / 100.0)))
                                .stroke(pct >= 85 ? Color.red : (pct >= 65 ? Color.orange : Brand.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(pct)%")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(Brand.accent)
                                .minimumScaleFactor(0.5)
                        }
                        .frame(width: 22, height: 22)
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(Brand.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Контекст \(pct)%")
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
            nearBottom = true
            hasUnseenBelow = false
            scrollToBottomNow(proxy: proxy, times: 5)
            return
        }
        if followOutput {
            if userDragging { return }
            if animated || Date().timeIntervalSince(lastAutoScroll) > 0.22 {
                lastAutoScroll = Date()
                scrollToBottomNow(proxy: proxy, times: 4)
            }
        } else {
            hasUnseenBelow = true
        }
    }

    private func scrollToBottomNow(proxy: ScrollViewProxy, times: Int) {
        Task { @MainActor in
            lastAutoScroll = Date()
            if let lastId = vm.entries.last?.id { proxy.scrollTo(lastId, anchor: .bottom) }
            proxy.scrollTo("bottom", anchor: .bottom)
            var delayNs: UInt64 = 80_000_000
            var okStreak = 0
            for _ in 0..<max(1, times) {
                try? await Task.sleep(nanoseconds: delayNs)
                let atBottom = bottomY >= -40 && bottomY <= scrollViewportH + 160
                if atBottom {
                    okStreak += 1
                    if okStreak >= 2 { return }
                } else {
                    okStreak = 0
                    if let lastId = vm.entries.last?.id { proxy.scrollTo(lastId, anchor: .bottom) }
                    proxy.scrollTo("bottom", anchor: .bottom)
                    lastAutoScroll = Date()
                }
                delayNs = min(delayNs * 2, 500_000_000)
            }
            DiagLog.add("scroll: не дошли до низа (bottomY=\(Int(bottomY)) vh=\(Int(scrollViewportH)) entries=\(vm.entries.count))")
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

    private var bashRunningCount: Int { bashItems.filter { $0.isRunning }.count }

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
        Button { showPlusSheet = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
    }

    private var statusPillsRow: some View {
            HStack(spacing: 8) {
                Button { showBashSheet = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "terminal").font(.system(size: 13))
                        Text(bashRunningCount > 0 ? "Bash · \(bashRunningCount) в работе" : (bashItems.isEmpty ? "Bash" : "Bash · \(bashItems.count)"))
                            .font(.system(size: 13, weight: .medium))
                        ZStack {
                            if bashIsRunning { ProgressView().scaleEffect(0.45) }
                        }
                        .frame(width: 12, height: 12)
                    }
                    .foregroundStyle(bashIsRunning ? Brand.cyan : Color.primary).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.plain)
                Button { showTasksAgents = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet.rectangle").font(.system(size: 12))
                        Text("Прогресс \(todoProgress.0)/\(todoProgress.1)").font(.system(size: 13, weight: .medium)).monospacedDigit()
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

                HStack(alignment: .center) {
                    TextField(tr("Введите сообщение…", "Type a message…"), text: $draft, axis: .vertical)
                        .lineLimit(6)
                        .font(.system(size: 16.5 * fontScale))
                        .lineSpacing(4)
                        .focused($inputFocused)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 6)
                        .scrollContentBackground(.hidden)
                }
                .frame(minHeight: 56, alignment: .center)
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
                                Button("Внедрить") { Task { await vm.steerQueued([q.id]) } }.font(.caption2)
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
                                Text(it.isRunning ? "выполняется…" : (it.isError ? "ошибка" : "готово"))
                                    .font(.caption2)
                                    .foregroundStyle(it.isError ? Color.red : (it.isRunning ? Brand.accent : Color.secondary))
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


private struct ChatOptionsSheet: View {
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

    @Environment(\.dismiss) private var dismiss

    private func fire(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { action() }
    }

    private func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button { fire(action) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.body).foregroundStyle(Brand.accent).frame(width: 26)
                Text(title).font(.body).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(tr("Поиск в чате", "Find in chat"), "magnifyingglass", onSearch)
                    row(sessionMaxNotify ? "MAX-уведомления чата: вкл" : "MAX-уведомления чата: выкл", sessionMaxNotify ? "bell.badge" : "bell.slash", onToggleNotify)
                }
                Section("Сессия") {
                    row(tr("Новая задача (ветка / среда)", "New task (branch / env)"), "plus.bubble", onNewTask)
                    row(tr("Подхватить живую сессию", "Take over session"), "hand.raised", onTakeover)
                    row("Выбрать модель", "sparkles", onModels)
                    row("Создать копию сессии (fork)", "arrow.branch", onFork)
                    row("Продолжить ответ", "play.fill", onContinue)
                    row("Сжать контекст", "arrow.down.right.and.arrow.up.left", onCompact)
                }
                Section("Проект") {
                    row("Файлы проекта", "folder", onFiles)
                    row("Изменения файлов (diff)", "plus.forwardslash.minus", onDiff)
                    row("План задач и подагенты", "checklist", onTasksAgents)
                    row("Git и diff рабочей папки", "arrow.triangle.branch", onGit)
                    row("Цель, рой и инструменты", "target", onGoalTools)
                }
                Section("Экспорт") {
                    row("Поделиться чатом (текст)", "square.and.arrow.up", onShareText)
                    row("Экспорт в файл .md", "doc.text", onExportMD)
                    row("Экспорт в PDF", "doc.richtext", onExportPDF)
                    row("Копировать всю переписку", "doc.on.doc", onCopyTranscript)
                }
                Section("Связь") {
                    row("Переподключиться", "arrow.clockwise", onReconnect)
                    row("Обновить разрешения и очередь", "hand.raised", onRefreshQueue)
                }
            }
            .navigationTitle("Меню чата")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}


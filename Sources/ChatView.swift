import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct UploadJob: Identifiable {
    let id: UUID
    let name: String
    var progress: Double
}

struct URLShareBox: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ChatView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm: ChatViewModel
    @StateObject private var dictation = DictationManager()

    @State private var draft = ""
    @FocusState private var inputFocused: Bool
    @State private var draftBeforeDictation = ""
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
    @State private var showGoalTools = false
    @State private var shareBox: URLShareBox?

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

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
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
                            } else {
                                ToolGroupView(entry: entry, sessionId: vm.sessionId, api: app.api)
                                    .id(entry.id)
                            }
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.items.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: lastLen) { _, _ in
                    guard vm.isRunning, Date().timeIntervalSince(lastAutoScroll) > 0.35 else { return }
                    lastAutoScroll = Date()
                    proxy.scrollTo("bottom", anchor: .bottom)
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
        Menu {
            Button { showModels = true } label: { Label("Выбрать модель", systemImage: "sparkles") }
            Button { showFileBrowser = true } label: { Label("Файлы проекта", systemImage: "folder") }
            Button { showChanges = true } label: { Label("Изменения файлов (diff)", systemImage: "plus.forwardslash.minus") }
            Button { showTasksAgents = true } label: { Label("План задач и подагенты", systemImage: "checklist") }
            Button { showGit = true } label: { Label("Git и diff рабочей папки", systemImage: "arrow.triangle.branch") }
            Button { showGoalTools = true } label: { Label("Цель, рой и инструменты", systemImage: "target") }
            Divider()
            ShareLink(item: vm.transcriptMarkdown()) {
                Label("Поделиться чатом (текст)", systemImage: "square.and.arrow.up")
            }
            Button { exportMarkdown() } label: { Label("Экспорт в файл .md", systemImage: "doc.text") }
            Button { exportPDF() } label: { Label("Экспорт в PDF", systemImage: "doc.richtext") }
            Button {
                UIPasteboard.general.string = vm.transcriptMarkdown()
                vm.noticeText = "Переписка скопирована"
            } label: {
                Label("Копировать всю переписку", systemImage: "doc.on.doc")
            }
            Divider()
            Button {
                Task { if let sid = await vm.forkSession() { app.requestedSessionID = sid } }
            } label: {
                Label("Создать копию сессии (fork)", systemImage: "arrow.branch")
            }
            Button { Task { await vm.runSessionAction("continue") } } label: {
                Label("Продолжить ответ", systemImage: "play.fill")
            }
            Button { confirmCompact = true } label: {
                Label("Сжать контекст", systemImage: "arrow.down.right.and.arrow.up.left")
            }
            Divider()
            Button { vm.reconnectNow() } label: { Label("Переподключиться", systemImage: "arrow.clockwise") }
            Button { Task { await vm.refreshPending(); await vm.refreshPrompts() } } label: {
                Label("Обновить разрешения и очередь", systemImage: "hand.raised")
            }
        } label: {
            HStack(spacing: 8) {
                if vm.isRunning { ProgressView().scaleEffect(0.7) }
                Image(systemName: "ellipsis.circle")
            }
        }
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
                    if let c = editCandidate { draft = c.text }
                    editCandidate = nil
                }
                Button("Откатить этот ход на сервере и изменить") {
                    if let c = editCandidate {
                        let text = c.text
                        Task {
                            await vm.undoTurn(c.turnId)
                            draft = text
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
                NavigationStack { SettingsPageView(showsClose: true).environmentObject(app) }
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
            .sheet(isPresented: $showGoalTools) { GoalAndToolsSheet(sessionId: vm.sessionId, api: app.api) }
            .sheet(isPresented: $showGit) { GitProjectSheet(api: app.api, sessionId: vm.sessionId) }
            .sheet(item: $shareBox) { box in ShareURLsView(urls: box.urls) }
    }

    private var life1: some View {
        sheets2
            .onAppear {
                vm.sessionTitle = title
                vm.onLocalNotify = { t, b in LocalNotifier.send(title: t, body: b) }
                vm.start()
                if let initDraft = app.takeInitialDraft(sessionId: vm.sessionId) {
                    draft = initDraft.text
                    if initDraft.autoSend {
                        Task { try? await Task.sleep(nanoseconds: 400_000_000); await submitIfAuto(initDraft.text) }
                    }
                }
            }
            .onDisappear {
                vm.stop()
                dictation.stop()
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
            .onChange(of: dictation.transcript) { _, t in
                if dictation.isRecording || !t.isEmpty {
                    let prefix = draftBeforeDictation.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft = prefix.isEmpty ? t : prefix + " " + t
                }
            }
            .onChange(of: dictation.errorText) { _, e in
                if let e, !e.isEmpty { vm.errorText = e }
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
        case "retry":
            let txt = item.text.isEmpty ? "Повтори предыдущее действие" : item.text
            Task { await vm.send(text: txt, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: [], maxNotify: app.maxNotifyEnabled, steer: vm.isRunning) }
        default: break
        }
    }

    private func submitIfAuto(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft = ""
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
                Text("Контекст \(pct)%").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(Color.secondary.opacity(0.06))
    }

    private var canSend: Bool {
        !hasPendingUploads && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private func submit(steer: Bool) {
        guard canSend else { return }
        let text = draft
        let files = attachments
        draft = ""
        attachments = []
        inputFocused = false
        Task {
            await vm.send(text: text, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: files, maxNotify: app.maxNotifyEnabled, steer: steer)
        }
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            slashMenu
            queueBar

            if !attachments.isEmpty || !activeUploads.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(attachments.enumerated()), id: \.offset) { idx, att in
                            HStack(spacing: 6) {
                                if att.isImage, let ui = UIImage(data: att.localData) {
                                    Image(uiImage: ui).resizable().scaledToFill().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 5))
                                } else {
                                    Image(systemName: "doc.fill").font(.caption).foregroundStyle(Brand.cyan)
                                }
                                Text(att.name).font(.caption2).lineLimit(1).frame(maxWidth: 130)
                                Button { attachments.remove(at: idx) } label: {
                                    Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.12)).clipShape(Capsule())
                        }
                        ForEach(activeUploads) { job in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text(job.name).font(.caption2).lineLimit(1).frame(maxWidth: 110)
                                    Text("\(Int(job.progress * 100))%").font(.caption2).foregroundStyle(Brand.mint)
                                }
                                ProgressView(value: job.progress).frame(width: 110)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }

            HStack(spacing: 10) {
                TextField(tr("Введите сообщение…", "Type a message…"), text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .focused($inputFocused)

                Button { toggleDictation() } label: {
                    Image(systemName: dictation.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(dictation.isRecording ? Color.red : Brand.cyan)
                }
                .buttonStyle(.plain)

                if vm.isRunning {
                    Button { submit(steer: true) } label: {
                        Image(systemName: "bolt.circle.fill").font(.system(size: 30)).foregroundStyle(canSend ? Brand.mint : Color.secondary)
                    }
                    .buttonStyle(.plain).disabled(!canSend)
                    .accessibilityLabel("Внедрить сразу (steer)")
                    Button { submit(steer: false) } label: {
                        Image(systemName: "tray.and.arrow.up.fill").font(.system(size: 26)).foregroundStyle(canSend ? Brand.cyan : Color.secondary)
                    }
                    .buttonStyle(.plain).disabled(!canSend)
                    .accessibilityLabel("Поставить в очередь")
                    Button { vm.abort() } label: {
                        Image(systemName: "stop.circle.fill").font(.system(size: 32)).foregroundStyle(Color.red.opacity(0.88))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { submit(steer: false) } label: {
                        if hasPendingUploads { ProgressView().frame(width: 34, height: 34) }
                        else { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)).foregroundStyle(canSend ? Brand.mint : Color.secondary) }
                    }
                    .buttonStyle(.plain).disabled(!canSend)
                }
            }

            HStack(spacing: 6) {
                if inputFocused {
                    Button { inputFocused = false } label: {
                        Label("Скрыть клавиатуру", systemImage: "keyboard.chevron.compact.down")
                            .font(.caption.weight(.medium)).foregroundStyle(Brand.cyan)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Brand.cyan.opacity(0.14)).clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button { if !draft.hasPrefix("/") { draft = "/" + draft } } label: {
                    Text("/").font(.caption.weight(.bold))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.10)).clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if UIPasteboard.general.hasImages {
                    Button { pasteImageFromClipboard() } label: {
                        Label("Из буфера", systemImage: "clipboard")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Brand.cyan.opacity(0.16)).clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                        Label("Фото", systemImage: "photo.on.rectangle")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.10)).clipShape(Capsule())
                    }
                    Button { showFileImporter = true } label: {
                        Label("Файл", systemImage: "paperclip")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.10)).clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button { showFileBrowser = true } label: { chipLabel(text: "Файлы", systemImage: "folder") }.buttonStyle(.plain)
                    Button { showChanges = true } label: { chipLabel(text: "Diff", systemImage: "plus.forwardslash.minus") }.buttonStyle(.plain)
                    Button { showTasksAgents = true } label: { chipLabel(text: "Задачи", systemImage: "checklist") }.buttonStyle(.plain)

                    Button { showModels = true } label: { chipLabel(text: modelLabel, systemImage: "sparkles") }
                        .buttonStyle(.plain)

                    Menu {
                        Button { app.permissionMode = "" } label: { Label("Как у сессии/сервера", systemImage: app.permissionMode.isEmpty ? "checkmark" : "circle") }
                        Button { app.permissionMode = "auto" } label: { Label("Авто (auto)", systemImage: app.permissionMode == "auto" ? "checkmark" : "circle") }
                        Button { app.permissionMode = "manual" } label: { Label("Спрашивать (manual)", systemImage: app.permissionMode == "manual" ? "checkmark" : "circle") }
                        Button { app.permissionMode = "yolo" } label: { Label(tr("Не спрашивать (yolo)", "Do not ask (yolo)"), systemImage: app.permissionMode == "yolo" ? "checkmark" : "circle") }
                    } label: { chipLabel(text: permShortLabel, systemImage: "hand.raised") }

                    Button { app.planMode.toggle() } label: {
                        chipLabel(text: app.planMode ? "План: вкл" : "План", systemImage: app.planMode ? "checkmark.rectangle" : "rectangle")
                            .foregroundStyle(app.planMode ? Brand.mint : Color.secondary)
                    }
                    .buttonStyle(.plain)

                    Button { showGoalTools = true } label: { chipLabel(text: vm.promptExtras.swarmMode ? "Рой: вкл" : "Цель", systemImage: "target") }
                        .buttonStyle(.plain)

                    Menu {
                        Button("Как у модели") { app.thinkingLevel = "" }
                        Button(tr("Низкие (low)", "Low")) { app.thinkingLevel = "low" }
                        Button(tr("Средние (medium)", "Medium")) { app.thinkingLevel = "medium" }
                        Button(tr("Высокие (high)", "High")) { app.thinkingLevel = "high" }
                    } label: { chipLabel(text: app.thinkingLevel.isEmpty ? "Думает: авто" : "Думает: \(app.thinkingLevel)", systemImage: "brain") }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color(UIColor.systemBackground).opacity(0.95))
        .overlay(Divider(), alignment: .top)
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

    private func toggleDictation() {
        if dictation.isRecording {
            draftBeforeDictation = ""
            dictation.stop()
        } else {
            draftBeforeDictation = draft
            dictation.toggle()
        }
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
        shareBox = URLShareBox(urls: [u])
    }

    private func exportPDF() {
        guard let u = ChatExporter.makePDFFile(title: title, text: vm.transcriptMarkdown()) else { return }
        shareBox = URLShareBox(urls: [u])
    }
}

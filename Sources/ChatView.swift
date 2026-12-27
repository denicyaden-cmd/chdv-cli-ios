import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct ChatView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm: ChatViewModel

    @State private var draft = ""
    @State private var showModels = false
    @State private var showSettings = false
    @State private var confirmCompact = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var attachments: [UploadedFile] = []
    @State private var uploadingFiles = 0
    @State private var lastAutoScroll = Date.distantPast

    let title: String

    init(sessionId: String, api: APIClient, title: String) {
        _vm = StateObject(wrappedValue: ChatViewModel(sessionId: sessionId, api: api))
        self.title = title
    }

    private var photoToken: String {
        photoItem?.itemIdentifier ?? ""
    }

    private var lastLen: Int {
        guard let last = vm.items.last else { return 0 }
        return last.text.count + last.output.count + last.inputText.count
    }

    var body: some View {
        VStack(spacing: 0) {
            if vm.connState != .online {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text(vm.connState == .connecting ? "Подключение к ноутбуку…" : "Нет связи с ноутбуком. Переподключение…")
                        .font(.caption)
                    Spacer()
                    Button("Повторить") { vm.reconnectNow() }.font(.caption.weight(.medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.14))
            }
            if let err = vm.errorText, !err.isEmpty {
                HStack(alignment: .top) {
                    Text(err).font(.caption).foregroundStyle(Color.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { vm.errorText = nil } label: { Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary) }
                }
                .padding(10)
                .background(Color.red.opacity(0.10))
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
                                Button(vm.loadingOlder ? "Загружаю…" : "Загрузить ранние сообщения") {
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
                                Text(vm.connState == .online ? "Сообщений пока нет — напишите запрос ниже" : "Загрузка истории…")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.top, 60)
                        }
                        ForEach(vm.items) { item in
                            ChatItemRow(item: item).id(item.id)
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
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
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .frame(maxHeight: 280)
            }

            composerBar
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    Menu {
                        Button { showModels = true } label: {
                            Label("Выбрать модель", systemImage: "sparkles")
                        }
                        ShareLink(item: vm.transcriptMarkdown()) {
                            Label("Поделиться чатом", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button { Task { await vm.runSessionAction("continue") } } label: {
                            Label("Продолжить ответ", systemImage: "play.fill")
                        }
                        Button { confirmCompact = true } label: {
                            Label("Сжать контекст", systemImage: "arrow.down.right.and.arrow.up.left")
                        }
                        Divider()
                        Button { vm.reconnectNow() } label: {
                            Label("Переподключиться", systemImage: "arrow.clockwise")
                        }
                        Button { Task { await vm.refreshPending() } } label: {
                            Label("Обновить запросы разрешений", systemImage: "hand.raised")
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if vm.isRunning { ProgressView().scaleEffect(0.7) }
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
        }
        .confirmationDialog("Сжать контекст сессии?", isPresented: $confirmCompact) {
            Button("Сжать контекст") { Task { await vm.runSessionAction("compact") } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("История будет свёрнута в краткое резюме для экономии контекста модели.")
        }
        .sheet(isPresented: $showModels) {
            ModelPickerSheet().environmentObject(app)
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsPageView(showsClose: true)
                    .environmentObject(app)
            }
        }
        .onAppear {
            vm.sessionTitle = title
            vm.onLocalNotify = { t, b in LocalNotifier.send(title: t, body: b) }
            vm.start()
        }
        .onDisappear { vm.stop() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, vm.connState != .online { vm.reconnectNow() }
        }
        .onChange(of: photoToken) { _, token in
            guard !token.isEmpty, let item = photoItem else { return }
            Task { @MainActor in
                await handlePhoto(item)
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                Task { @MainActor in await handleFile(url) }
            case .failure(let err):
                vm.errorText = "Файл не выбран: \(err.localizedDescription)"
            }
        }
    }

    private var modelLabel: String {
        let m = app.selectedModel.isEmpty ? vm.agentModel : app.selectedModel
        if m.isEmpty { return "Модель" }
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
            Circle()
                .fill(!vm.pending.isEmpty ? Color.orange : (vm.isRunning ? Brand.cyan : Brand.accent))
                .frame(width: 7, height: 7)
            Text(!vm.pending.isEmpty ? "Ждёт твоего ответа" : (vm.isRunning ? "Агент работает…" : "Готово"))
                .font(.caption2.weight(.medium))
            Spacer()
            if vm.contextMax > 0 {
                let pct = Int(Double(vm.contextTokens) / Double(max(1, vm.contextMax)) * 100)
                Text("Контекст \(pct)%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.06))
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            if !attachments.isEmpty || uploadingFiles > 0 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(attachments.enumerated()), id: \.offset) { idx, att in
                            HStack(spacing: 6) {
                                if att.isImage, let ui = UIImage(data: att.localData) {
                                    Image(uiImage: ui).resizable().scaledToFill().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 5))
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
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                        }
                        if uploadingFiles > 0 {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.7)
                                Text("Загрузка файла…").font(.caption2)
                            }
                            .padding(6)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }

            HStack(spacing: 10) {
                TextField("Введите сообщение…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                if vm.isRunning {
                    Button { vm.abort() } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(Color.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(action: sendNow) {
                        if uploadingFiles > 0 {
                            ProgressView().frame(width: 34, height: 34)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(canSend ? Brand.mint : Color.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Фото", systemImage: "photo.on.rectangle")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.10))
                            .clipShape(Capsule())
                    }
                    Button { showFileImporter = true } label: {
                        Label("Файл", systemImage: "paperclip")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.10))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button { showModels = true } label: {
                        chipLabel(text: modelLabel, systemImage: "sparkles")
                    }
                    .buttonStyle(.plain)

                    Menu {
                        Button { app.permissionMode = "" } label: { Label("Как у сессии/сервера", systemImage: app.permissionMode.isEmpty ? "checkmark" : "circle") }
                        Button { app.permissionMode = "auto" } label: { Label("Авто (auto)", systemImage: app.permissionMode == "auto" ? "checkmark" : "circle") }
                        Button { app.permissionMode = "manual" } label: { Label("Спрашивать (manual)", systemImage: app.permissionMode == "manual" ? "checkmark" : "circle") }
                        Button { app.permissionMode = "yolo" } label: { Label("Не спрашивать (yolo)", systemImage: app.permissionMode == "yolo" ? "checkmark" : "circle") }
                    } label: {
                        chipLabel(text: permShortLabel, systemImage: "hand.raised")
                    }

                    Button { app.planMode.toggle() } label: {
                        chipLabel(text: app.planMode ? "План: вкл" : "План", systemImage: app.planMode ? "checkmark.rectangle" : "rectangle")
                            .foregroundStyle(app.planMode ? Brand.mint : Color.secondary)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        Button("Как у модели") { app.thinkingLevel = "" }
                        Button("Низкие (low)") { app.thinkingLevel = "low" }
                        Button("Средние (medium)") { app.thinkingLevel = "medium" }
                        Button("Высокие (high)") { app.thinkingLevel = "high" }
                    } label: {
                        chipLabel(text: app.thinkingLevel.isEmpty ? "Думает: авто" : "Думает: \(app.thinkingLevel)", systemImage: "brain")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(UIColor.systemBackground).opacity(0.95))
        .overlay(Divider(), alignment: .top)
    }

    private func chipLabel(text: String, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).font(.caption2)
            Text(text).font(.caption).lineLimit(1)
        }
        .foregroundStyle(Color.secondary)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Color.secondary.opacity(0.10))
        .clipShape(Capsule())
    }

    private var canSend: Bool {
        uploadingFiles == 0 && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private func sendNow() {
        let text = draft
        let files = attachments
        draft = ""
        attachments = []
        Task { await vm.send(text: text, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: files, maxNotify: app.maxNotifyEnabled) }
    }

    private func uploadBytes(_ data: Data, name: String, mime: String) async {
        uploadingFiles += 1
        defer { uploadingFiles -= 1 }
        do {
            let uploaded = try await vm.api.uploadFile(data: data, filename: name, mimeType: mime)
            attachments.append(uploaded)
        } catch {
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
        let name = "photo-\(Int(Date().timeIntervalSince1970)).jpg"
        await uploadBytes(jpeg, name: name, mime: "image/jpeg")
    }

    private func makeJPEG(from data: Data) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 1600
        let side = max(img.size.width, img.size.height)
        if side <= maxSide {
            return img.jpegData(compressionQuality: 0.85)
        }
        let ratio = maxSide / side
        let newSize = CGSize(width: (img.size.width * ratio).rounded(), height: (img.size.height * ratio).rounded())
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let scaled = renderer.image { _ in img.draw(in: CGRect(origin: .zero, size: newSize)) }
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
}

struct ModelPickerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    app.selectedModel = ""
                    dismiss()
                } label: {
                    HStack {
                        Text("По умолчанию (конфиг сервера)").foregroundStyle(.primary)
                        Spacer()
                        if app.selectedModel.isEmpty { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                    }
                }
                Section(header: Text("Доступные модели")) {
                    ForEach(app.models) { m in
                        Button {
                            app.selectedModel = m.alias
                            dismiss()
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.display).font(.subheadline).foregroundStyle(.primary)
                                    Text(m.alias).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if app.selectedModel == m.alias { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Выбор модели")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task {
                if app.models.isEmpty { app.loadModels() }
            }
        }
    }
}

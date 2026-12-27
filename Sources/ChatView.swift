import SwiftUI

struct ChatView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm: ChatViewModel
    @State private var draft = ""
    @State private var showModels = false
    @State private var lastAutoScroll = Date.distantPast

    init(sessionId: String, api: APIClient, title: String) {
        _vm = StateObject(wrappedValue: ChatViewModel(sessionId: sessionId, api: api))
        self.title = title
    }

    let title: String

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

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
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
                    if vm.isRunning { ProgressView().scaleEffect(0.75) }
                    Button { showModels = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    Menu {
                        Button { vm.reconnectNow() } label: { Label("Переподключиться", systemImage: "arrow.clockwise") }
                        Button { app.loadModels(); Task { await vm.refreshPending() } } label: { Label("Обновить данные", systemImage: "arrow.triangle.2.circlepath") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showModels) { ModelPickerSheet().environmentObject(app) }
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, vm.connState != .online { vm.reconnectNow() }
        }
    }

    private var modelLabel: String {
        let m = app.selectedModel.isEmpty ? vm.agentModel : app.selectedModel
        if m.isEmpty { return "Модель по умолчанию" }
        if let found = app.models.first(where: { $0.alias == m }) { return found.display }
        return m.components(separatedBy: "/").last ?? m
    }

    private var composerBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                TextField("Введите сообщение…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.secondary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .submitLabel(.send)
                    .onSubmit {
                        let t = draft
                        draft = ""
                        Task { await vm.send(text: t, model: app.selectedModel) }
                    }
                if vm.isRunning {
                    Button { vm.abort() } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(Color.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        let t = draft
                        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        draft = ""
                        Task { await vm.send(text: t, model: app.selectedModel) }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(Brand.mint)
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            HStack(spacing: 8) {
                Button { showModels = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").font(.caption2)
                        Text(modelLabel).font(.caption).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(vm.isRunning ? "Агент работает…" : "Готово")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(UIColor.systemBackground).opacity(0.95))
        .overlay(Divider(), alignment: .top)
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
                Section("Доступные модели") {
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

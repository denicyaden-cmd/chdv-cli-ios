import SwiftUI

struct TaskSessionCard: Identifiable {
    let id: String
    let session: SessionVM
    let pending: [InteractionVM]
}

@MainActor
final class TasksCenterStore: ObservableObject {
    @Published var items: [TaskSessionCard] = []
    @Published var loading = false
    @Published var errorText = ""
    @Published var busyId: String?

    let api: APIClient
    init(api: APIClient) { self.api = api }

    var runningCount: Int { items.filter { $0.session.activity == "running" }.count }
    var waitingCount: Int { items.filter { !$0.pending.isEmpty }.count }

    func refresh() async {
        do {
            let all = try await api.sessions(archived: false)
            let candidates = all.filter { $0.activity == "running" || ($0.pendingInteraction != "none" && !$0.pendingInteraction.isEmpty) }
            var cards: [TaskSessionCard] = []
            for s in candidates {
                let pend = (try? await api.pendingInteractionsList(sessionId: s.id)) ?? []
                cards.append(TaskSessionCard(id: s.id, session: s, pending: pend))
            }
            cards.sort { a, b in
                if a.pending.isEmpty != b.pending.isEmpty { return !a.pending.isEmpty }
                return a.session.updatedAt > b.session.updatedAt
            }
            self.items = cards
            self.errorText = ""
        } catch {
            if items.isEmpty { errorText = "Не удалось получить задачи: \(error.localizedDescription)" }
        }
    }

    func respond(sid: String, interactionId: String, decision: String) async {
        busyId = interactionId
        defer { busyId = nil }
        try? await api.respondApproval(sessionId: sid, interactionId: interactionId, decision: decision, sessionScope: false)
        await refresh()
    }

    func stopSession(_ sid: String) async {
        busyId = sid
        defer { busyId = nil }
        try? await api.runSessionAction(sessionId: sid, action: "cancel", body: [:])
        await refresh()
    }
}

struct TasksCenterView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var store: TasksCenterStore
    @State private var path = NavigationPath()
    @State private var creating = false
    @State private var showNewTask = false
    @State private var showSigning = false

    init(api: APIClient) {
        _store = StateObject(wrappedValue: TasksCenterStore(api: api))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        statCard(title: tr("Ждут решения", "Need answer"), value: store.waitingCount, color: Color.orange)
                        statCard(title: tr("Работают сейчас", "Running"), value: store.runningCount, color: Brand.accent)
                    }

                    ServerHealthCard(api: app.api)

                    QuickTemplatesSection()
                        .environmentObject(app)

                    Button { showSigning = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "iphone.badge.play").font(.title3).foregroundStyle(Brand.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Подпись iPhone и авто-установка").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text("Сроки 7-дневных профилей, очередь и авто-установка по Wi-Fi").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(14).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)

                    if !store.errorText.isEmpty {
                        Text(store.errorText).font(.caption).foregroundStyle(.red)
                    }

                    if store.items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: store.loading ? "hourglass" : "checkmark.circle")
                                .font(.system(size: 34)).foregroundStyle(Brand.accent)
                            Text(store.loading ? tr("Загрузка…", "Loading…") : tr("Сейчас нет агентов в работе и запросов на решение", "No running agents or pending approvals right now"))
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Text("Здесь собираются все живые задачи сервера и разрешения, которых ждёт агент. Список обновляется каждые 5 секунд.")
                                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .padding(24).frame(maxWidth: .infinity)
                        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 18))
                    }

                    ForEach(store.items) { card in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Circle().fill(card.pending.isEmpty ? Brand.accent : Color.orange).frame(width: 8, height: 8)
                                Text(card.pending.isEmpty ? "Работает" : "Ждёт решения")
                                    .font(.caption.weight(.semibold)).foregroundStyle(card.pending.isEmpty ? Brand.accent : Color.orange)
                                Spacer()
                                Text(TimeText.fromISO(card.session.updatedAt)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(card.session.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                            Text(card.session.projectShortName).font(.caption2).foregroundStyle(.secondary)
                            if !card.session.lastPrompt.isEmpty {
                                Text(card.session.lastPrompt).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }

                            if !card.pending.isEmpty {
                                ForEach(card.pending.prefix(3)) { p in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(p.kind == "approval" ? "\(p.toolName): \(p.action)".trimmingCharacters(in: CharacterSet(charactersIn: ": ")) : "Вопрос от агента")
                                            .font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                        if p.kind == "approval" {
                                            HStack(spacing: 10) {
                                                Button { Task { await store.respond(sid: card.id, interactionId: p.id, decision: "rejected") } } label: {
                                                    Text("Отклонить").font(.caption.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 7)
                                                        .background(Color.secondary.opacity(0.14)).clipShape(RoundedRectangle(cornerRadius: 9))
                                                }.buttonStyle(.plain)
                                                Button { Task { await store.respond(sid: card.id, interactionId: p.id, decision: "approved") } } label: {
                                                    Text(store.busyId == p.id ? "…" : "Разрешить").font(.caption.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 7)
                                                        .background(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 9))
                                                }.buttonStyle(.plain).disabled(store.busyId != nil)
                                            }
                                        }
                                    }
                                    .padding(10).background(Color.orange.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }

                            HStack(spacing: 12) {
                                Button {
                                    Task {
                                        try? await app.api.runSessionAction(sessionId: card.id, action: "takeover", body: [:])
                                        path.append(card.session.id)
                                    }
                                } label: {
                                    Label("Подхватить", systemImage: "hand.raised")
                                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                }.buttonStyle(.plain)
                                Button { path.append(card.session.id) } label: {
                                    Label("Открыть чат", systemImage: "bubble.left")
                                        .font(.caption.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Brand.accent.opacity(0.15)).foregroundStyle(Brand.accent).clipShape(Capsule())
                                }.buttonStyle(.plain)
                                Spacer()
                                if card.session.activity == "running" {
                                    Button { Task { await store.stopSession(card.id) } } label: {
                                        Label("Стоп", systemImage: "stop.circle")
                                            .font(.caption.weight(.medium)).foregroundStyle(.red)
                                    }.buttonStyle(.plain).disabled(store.busyId != nil)
                                }
                            }
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(14)
            }
            .navigationTitle(tr("Задачи", "Tasks"))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.refresh() }
            .navigationDestination(for: String.self) { sid in
                ChatView(sessionId: sid, api: app.api, title: store.items.first(where: { $0.id == sid })?.session.displayTitle ?? "Сессия")
                    .environmentObject(app)
            }
            .sheet(isPresented: $showNewTask) { NewTaskSheet(onCreated: { sid in app.requestedSessionID = sid }).environmentObject(app) }
            .sheet(isPresented: $showSigning) { NavigationStack { SigningStatusView().environmentObject(app) } }
        .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNewTask = true } label: {
                        if creating { ProgressView().scaleEffect(0.8) } else { Image(systemName: "plus.bubble.fill") }
                    }.disabled(creating)
                }
            }
            .task {
                await store.refresh()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    if Task.isCancelled { break }
                    await store.refresh()
                }
            }
        }
    }

    private func statCard(title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(value)").font(.title2.weight(.bold)).foregroundStyle(color)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func createQuick() {
        creating = true
        Task {
            defer { creating = false }
            let root = app.workspaceRoot.isEmpty ? "/home/denya" : app.workspaceRoot
            if let sid = try? await app.api.createSession(workspaceRoot: root) {
                path.append(sid)
            }
        }
    }
}

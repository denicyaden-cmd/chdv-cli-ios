import SwiftUI

@MainActor
final class SessionsStore: ObservableObject {
    @Published var activeItems: [SessionVM] = []
    @Published var archivedItems: [SessionVM] = []
    @Published var loading = false
    @Published var errorText: String?

    let api: APIClient
    init(api: APIClient) { self.api = api }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            async let a = api.sessions(archived: false)
            async let b = api.sessions(archived: true)
            let (act, arch) = try await (a, b)
            SessionReadTracker.migrateIfNeeded(act + arch)
            activeItems = act
            archivedItems = arch
            ChatCache.saveSessions(act, key: "active")
            ChatCache.saveSessions(arch, key: "archived")
            errorText = nil
        } catch {
            if activeItems.isEmpty {
                let cached = ChatCache.loadSessions(key: "active")
                if !cached.isEmpty { activeItems = cached }
                let cachedArch = ChatCache.loadSessions(key: "archived")
                if !cachedArch.isEmpty { archivedItems = cachedArch }
            }
            errorText = "Нет связи — показан локальный кэш (\(appTimeShort()))"
            DiagLog.add("обновление сессий ошибка: \(error.localizedDescription)")
        }
    }

    private func appTimeShort() -> String {
        let f = DateFormatter(); f.timeStyle = .short; return f.string(from: Date())
    }

    func create(in workspaceRoot: String) async -> String? {
        loading = true
        defer { loading = false }
        do {
            let sid = try await api.createSession(workspaceRoot: workspaceRoot)
            activeItems = try await api.sessions(archived: false)
            return sid
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    func archiveAllActive() async {
        let ids = activeItems.map { $0.id }
        guard !ids.isEmpty else { return }
        do {
            try await api.archiveSessions(ids: ids)
            await refresh()
        } catch { errorText = "Архивация: \(error.localizedDescription)" }
    }

    func archive(_ item: SessionVM) {
        activeItems.removeAll { $0.id == item.id }
        Task { try? await api.archiveSessions(ids: [item.id]); await refresh() }
    }

    func restore(_ item: SessionVM) {
        archivedItems.removeAll { $0.id == item.id }
        Task { try? await api.archiveSessions(ids: [item.id], restore: true); await refresh() }
    }

    func delete(_ item: SessionVM) async {
        do {
            try await api.deleteSession(sessionId: item.id)
            activeItems.removeAll { $0.id == item.id }
            archivedItems.removeAll { $0.id == item.id }
        } catch { errorText = "Удаление: \(error.localizedDescription)" }
    }

    func bulkArchive(_ ids: Set<String>, restore: Bool) async {
        guard !ids.isEmpty else { return }
        do {
            try await api.archiveSessions(ids: Array(ids), restore: restore)
            await refresh()
        } catch { errorText = error.localizedDescription }
    }

    func bulkDelete(_ ids: Set<String>) async {
        for id in ids { try? await api.deleteSession(sessionId: id) }
        await refresh()
    }

    func rename(_ item: SessionVM, to title: String) async -> Bool {
        do {
            try await api.renameSession(sessionId: item.id, title: title)
            await refresh()
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}

struct SessionRowView: View {
    let item: SessionVM
    var pinned: Bool = false
    @State private var readTick = 0

    private var dotColor: Color? {
        let _ = readTick
        if item.isRunning || item.hasPending { return Brand.statusRunning }
        if SessionReadTracker.isUnread(item) { return Brand.statusUnread }
        return nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                if let dot = dotColor { Circle().fill(dot).frame(width: 8, height: 8) }
            }
            .frame(width: 8, height: 8).padding(.top, 6)
            .onReceive(NotificationCenter.default.publisher(for: .chdvSessionReadChanged)) { note in
                if let sid = note.object as? String, sid == item.id { readTick += 1 }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                    if pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Brand.mint) }
                    if item.clientTag == "chdv-ios" { Image(systemName: "iphone").font(.caption2).foregroundStyle(Brand.cyan) }
                }
                if !item.lastPrompt.isEmpty {
                    Text(item.lastPrompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(item.projectShortName).font(.caption2).foregroundStyle(.secondary.opacity(0.8))
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text(TimeText.fromISO(item.updatedAt)).font(.caption2).foregroundStyle(.secondary)
                if item.hasPending {
                    Text(tr("Ждёт ответа", "Needs reply")).font(.caption2.weight(.medium)).foregroundStyle(.orange)
                } else if item.isRunning {
                    Text(tr("Думает…", "Thinking…")).font(.caption2).foregroundStyle(Brand.cyan)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct SessionsTabView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @StateObject private var store: SessionsStore
    @Binding var selectedTab: Int

    @State private var path = NavigationPath()
    @State private var segment = 0
    @State private var search = ""
    @State private var groupByProject = false
    @State private var renameTarget: SessionVM?
    @State private var renameText = ""
    @State private var deleteTarget: SessionVM?
    @State private var selectionMode = false
    @State private var showGlobalSearch = false
    @State private var selectedIds: Set<String> = []
    @State private var confirmBulkDelete = false
    @State private var confirmArchiveAll = false
    @State private var splitSelected: String?

    init(api: APIClient, selectedTab: Binding<Int>) {
        _store = StateObject(wrappedValue: SessionsStore(api: api))
        self._selectedTab = selectedTab
    }

    private var sourceItems: [SessionVM] { segment == 0 ? store.activeItems : store.archivedItems }

    private var filtered: [SessionVM] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? sourceItems : sourceItems.filter { $0.displayTitle.lowercased().contains(q) || $0.lastPrompt.lowercased().contains(q) || $0.workspaceRoot.lowercased().contains(q) }
        let pins = Set(app.pinnedSessionIDs)
        return base.sorted { a, b in
            if pins.contains(a.id) != pins.contains(b.id) { return pins.contains(a.id) }
            return a.updatedAt > b.updatedAt
        }
    }

    private var projectGroups: [(String, [SessionVM])] {
        var dict: [String: [SessionVM]] = [:]
        for item in filtered { dict[item.workspaceRoot, default: []].append(item) }
        let keys = dict.keys.sorted { a, b in (dict[a]?.first?.updatedAt ?? "") > (dict[b]?.first?.updatedAt ?? "") }
        return keys.map { ($0, dict[$0] ?? []) }
    }

    private var allKnown: [SessionVM] { store.activeItems + store.archivedItems }

    var body: some View {
        Group {
            if hSizeClass == .regular { ipadBody } else { phoneBody }
        }
        .sheet(isPresented: $showGlobalSearch) { GlobalSearchSheet().environmentObject(app) }
        .task { await initialLoad() }
        .onAppear {
            Task { await store.refresh() }
            if let d = app.incomingDraft { Task { await handleIncoming(d) } }
        }
        .onChange(of: app.requestedSessionID) { _, sid in
            guard let sid else { return }
            app.requestedSessionID = nil
            if hSizeClass == .regular { splitSelected = sid } else { path.append(sid) }
        }
        .onChange(of: app.incomingDraft) { _, draft in
            guard let draft else { return }
            Task { await handleIncoming(draft) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chdvSessionsRefresh)) { _ in
            Task { await store.refresh() }
        }
        .alert("Переименовать сессию", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField(tr("Новое название", "New title"), text: $renameText)
            Button(tr("Сохранить", "Save")) {
                if let target = renameTarget { let t = renameText; Task { _ = await store.rename(target, to: t) } }
                renameTarget = nil
            }
            Button("Отмена", role: .cancel) { renameTarget = nil }
        }
        .alert("Удалить сессию безвозвратно?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button(tr("Удалить", "Delete"), role: .destructive) {
                if let target = deleteTarget { Task { await store.delete(target) } }
                deleteTarget = nil
            }
            Button("Отмена", role: .cancel) { deleteTarget = nil }
        } message: { Text("История этой сессии будет удалена на сервере. Архивирование сохраняет сессию.") }
        .alert("Перенести все активные сессии в архив?", isPresented: $confirmArchiveAll) {
            Button("Все в архив") { Task { await store.archiveAllActive() } }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Сессии не удаляются — их можно вернуть из вкладки «Архив».") }
        .alert("Удалить выбранные сессии (\(selectedIds.count))?", isPresented: $confirmBulkDelete) {
            Button(tr("Удалить", "Delete"), role: .destructive) {
                let ids = selectedIds; selectedIds.removeAll(); selectionMode = false
                Task { await store.bulkDelete(ids) }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var phoneBody: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                segmentPicker
                errorBanner
                listContent(selectionEnabled: false)
                if selectionMode { bulkBar }
            }
            .navigationTitle(tr("Сессии", "Sessions"))
            .searchable(text: $search, prompt: tr("Поиск сессий", "Search sessions"))
            .navigationDestination(for: String.self) { sid in
                ChatView(sessionId: sid, api: store.api, title: allKnown.first(where: { $0.id == sid })?.displayTitle ?? "Сессия")
                    .environmentObject(app)
            }
            .toolbar { toolbarContent }
        }
    }

    private var ipadBody: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                segmentPicker
                listContent(selectionEnabled: false)
            }
            .navigationTitle(tr("Сессии", "Sessions"))
            .searchable(text: $search, prompt: tr("Поиск сессий", "Search sessions"))
            .toolbar { toolbarContent }
        } detail: {
            if let sid = splitSelected {
                NavigationStack {
                    ChatView(sessionId: sid, api: store.api, title: allKnown.first(where: { $0.id == sid })?.displayTitle ?? "Сессия")
                        .environmentObject(app)
                }
            } else {
                VStack(spacing: 10) {
                    Image("BrandLogo").resizable().scaledToFit().frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 18))
                    Text(tr("Выберите сессию слева или создайте новую", "Select a session on the left or create a new one")).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var segmentPicker: some View {
        Picker("Режим списка", selection: $segment) {
            Text("Активные (\(store.activeItems.count))").tag(0)
            Text("Архив (\(store.archivedItems.count))").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12).padding(.top, 6)
        .onChange(of: segment) { _, _ in selectedIds.removeAll() }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let err = store.errorText, !err.isEmpty, !store.activeItems.isEmpty {
            HStack {
                Text(err).font(.caption).foregroundStyle(.orange).lineLimit(2)
                Spacer()
                Button("Повторить") { Task { await store.refresh() } }.font(.caption)
            }
            .padding(.horizontal, 14).padding(.top, 6)
        }
    }

    @ViewBuilder
    private func listContent(selectionEnabled: Bool) -> some View {
        Group {
            if selectionMode {
                List {
                    ForEach(filtered) { item in
                        Button { toggleSelection(item.id) } label: {
                            HStack {
                                Image(systemName: selectedIds.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedIds.contains(item.id) ? Brand.mint : Color.secondary)
                                SessionRowView(item: item, pinned: app.pinnedSessionIDs.contains(item.id))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }.listStyle(.plain)
            } else if hSizeClass == .regular {
                List(selection: $splitSelected) {
                    ForEach(filtered) { item in
                        sessionRowContent(item)
                            .tag(item.id)
                    }
                }.listStyle(.plain)
            } else if groupByProject && !filtered.isEmpty {
                List {
                    ForEach(projectGroups, id: \.0) { root, items in
                        Section(header: Text(items.first?.projectShortName ?? root), footer: Text(root)) {
                            ForEach(items) { item in sessionRowContent(item) }
                        }
                    }
                }.listStyle(.plain)
            } else if filtered.isEmpty && !store.loading {
                emptyState
            } else {
                List { ForEach(filtered) { item in sessionRowContent(item) } }.listStyle(.plain)
            }
        }
        .refreshable { await store.refresh() }
    }

    private var bulkBar: some View {
        HStack(spacing: 14) {
            Text("Выбрано: \(selectedIds.count)").font(.caption.weight(.medium))
            Spacer()
            if segment == 0 {
                Button(tr("В архив", "Archive")) {
                    let ids = selectedIds; selectedIds.removeAll(); selectionMode = false
                    Task { await store.bulkArchive(ids, restore: false) }
                }.font(.caption)
            } else {
                Button(tr("Вернуть", "Restore")) {
                    let ids = selectedIds; selectedIds.removeAll(); selectionMode = false
                    Task { await store.bulkArchive(ids, restore: true) }
                }.font(.caption)
            }
            Button(tr("Удалить", "Delete")) { confirmBulkDelete = true }.font(.caption).foregroundStyle(.red).disabled(selectedIds.isEmpty)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(UIColor.secondarySystemBackground))
    }

    private func toggleSelection(_ id: String) {
        if selectedIds.contains(id) { selectedIds.remove(id) } else { selectedIds.insert(id) }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button { showGlobalSearch = true } label: {
                    Label("Поиск по сообщениям всех чатов", systemImage: "text.magnifyingglass")
                }
                Divider()
                Button {
                    confirmArchiveAll = true
                } label: {
                    Label("Все активные в архив", systemImage: "archivebox")
                }
                .disabled(store.activeItems.isEmpty)
                Button(selectionMode ? "Выйти из выбора" : "Выбрать несколько") {
                    selectionMode.toggle(); if !selectionMode { selectedIds.removeAll() }
                }
                Toggle(tr("Группировать по проектам", "Group by project"), isOn: $groupByProject)
                Button { Task { await store.refresh(); app.loadWorkspaces() } } label: {
                    Label(tr("Обновить список", "Refresh list"), systemImage: "arrow.clockwise")
                }
            } label: {
                Image(systemName: selectionMode ? "checkmark.circle" : "line.3.horizontal.decrease.circle")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { if let sid = await store.create(in: defaultRoot) { openNew(sid) } }
            } label: {
                ZStack {
                    if store.loading { ProgressView().scaleEffect(0.8) }
                    else { Image(systemName: "plus.bubble.fill") }
                }
                .frame(width: 26, height: 26)
            }
            .disabled(store.loading)
        }
    }

    private var defaultRoot: String { app.workspaceRoot.isEmpty ? "/home/denya" : app.workspaceRoot }

    private func openNew(_ sid: String) {
        if hSizeClass == .regular { splitSelected = sid } else { path.append(sid) }
    }

    private func initialLoad() async {
        await store.refresh()
        app.loadWorkspaces()
        app.loadModels()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if Task.isCancelled { break }
            if selectedTab == 1 { await store.refresh() }
        }
    }

    private func handleIncoming(_ draft: AppState.IncomingDraft) async {
        app.incomingDraft = nil
        if let sid = draft.sessionId {
            if !draft.text.isEmpty { app.registerInitialDraft(sessionId: sid, text: draft.text, autoSend: draft.autoSend) }
            openNew(sid)
        } else {
            if let sid = await store.create(in: defaultRoot) {
                if !draft.text.isEmpty { app.registerInitialDraft(sessionId: sid, text: draft.text, autoSend: draft.autoSend) }
                openNew(sid)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image("BrandLogo").resizable().scaledToFit().frame(width: 70, height: 70).clipShape(RoundedRectangle(cornerRadius: 18))
            Text(segment == 0 ? (store.loading ? "Загрузка…" : "Активных сессий нет") : "В архиве пусто")
                .font(.subheadline).foregroundStyle(.secondary)
            if segment == 0 {
                Button(tr("Создать сессию", "New session")) {
                    Task { if let sid = await store.create(in: defaultRoot) { openNew(sid) } }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Brand.mint).foregroundStyle(Brand.ink).clipShape(Capsule())
            }
            Spacer()
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func sessionRowContent(_ item: SessionVM) -> some View {
        Group {
            if hSizeClass == .regular {
                SessionRowView(item: item, pinned: app.pinnedSessionIDs.contains(item.id))
            } else {
                NavigationLink(value: item.id) {
                    SessionRowView(item: item, pinned: app.pinnedSessionIDs.contains(item.id))
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { deleteTarget = item } label: { Label(tr("Удалить", "Delete"), systemImage: "trash") }
            if segment == 0 {
                Button { store.archive(item) } label: { Label(tr("В архив", "Archive"), systemImage: "archivebox") }.tint(.indigo)
            } else {
                Button { store.restore(item) } label: { Label(tr("Вернуть", "Restore"), systemImage: "arrow.uturn.backward") }.tint(Brand.accent)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button { app.togglePin(item.id) } label: { Label(tr("Закрепить", "Pin"), systemImage: "pin") }.tint(Brand.mint)
            Button { startRename(item) } label: { Label(tr("Переименовать", "Rename"), systemImage: "pencil") }.tint(Brand.cyan)
        }
        .contextMenu {
            Button { app.togglePin(item.id) } label: {
                Label(app.pinnedSessionIDs.contains(item.id) ? "Открепить" : "Закрепить вверху", systemImage: "pin")
            }
            Button { startRename(item) } label: { Label(tr("Переименовать", "Rename"), systemImage: "pencil") }
            Button {
                if segment == 0 { store.archive(item) } else { store.restore(item) }
            } label: {
                Label(segment == 0 ? tr("В архив", "Archive") : "Вернуть из архива", systemImage: "archivebox")
            }
            Divider()
            Button(role: .destructive) { deleteTarget = item } label: { Label("Удалить сессию", systemImage: "trash") }
        }
    }

    private func startRename(_ item: SessionVM) {
        renameTarget = item
        renameText = item.title.isEmpty ? item.displayTitle : item.title
    }
}

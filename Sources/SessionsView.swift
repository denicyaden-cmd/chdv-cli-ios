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
            activeItems = act
            archivedItems = arch
            errorText = nil
        } catch {
            if activeItems.isEmpty { errorText = error.localizedDescription }
            DiagLog.add("обновление сессий ошибка: \(error.localizedDescription)")
        }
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
            DiagLog.add("создание сессии ошибка: \(error.localizedDescription)")
            return nil
        }
    }

    func archive(_ item: SessionVM) {
        activeItems.removeAll { $0.id == item.id }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.api.archiveSessions(ids: [item.id])
                await self.refresh()
            } catch { await self.refresh() }
        }
    }

    func restore(_ item: SessionVM) {
        archivedItems.removeAll { $0.id == item.id }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.api.archiveSessions(ids: [item.id], restore: true)
                await self.refresh()
            } catch { await self.refresh() }
        }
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

    private var dotColor: Color {
        if item.pendingInteraction != "none" && !item.pendingInteraction.isEmpty { return Color.orange }
        if item.activity == "running" { return Brand.cyan }
        return Brand.accent
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(dotColor).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if item.clientTag == "chdv-ios" {
                        Image(systemName: "iphone").font(.caption2).foregroundStyle(Brand.cyan)
                    }
                }
                if !item.lastPrompt.isEmpty {
                    Text(item.lastPrompt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text(item.projectShortName)
                    .font(.caption2)
                    .foregroundStyle(.secondary.opacity(0.8))
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text(TimeText.fromISO(item.updatedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if item.pendingInteraction != "none" && !item.pendingInteraction.isEmpty {
                    Text("Ждёт ответа")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                } else if item.activity == "running" {
                    Text("Думает…")
                        .font(.caption2)
                        .foregroundStyle(Brand.cyan)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct SessionsTabView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var store: SessionsStore
    @Binding var selectedTab: Int

    @State private var path = NavigationPath()
    @State private var segment = 0
    @State private var search = ""
    @State private var groupByProject = false
    @State private var renameTarget: SessionVM?
    @State private var renameText = ""

    init(api: APIClient, selectedTab: Binding<Int>) {
        _store = StateObject(wrappedValue: SessionsStore(api: api))
        self._selectedTab = selectedTab
    }

    private var sourceItems: [SessionVM] {
        segment == 0 ? store.activeItems : store.archivedItems
    }

    private var filtered: [SessionVM] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sourceItems }
        return sourceItems.filter { $0.displayTitle.lowercased().contains(q) || $0.lastPrompt.lowercased().contains(q) || $0.workspaceRoot.lowercased().contains(q) }
    }

    private var projectGroups: [(String, [SessionVM])] {
        var dict: [String: [SessionVM]] = [:]
        for item in filtered { dict[item.workspaceRoot, default: []].append(item) }
        let keys = dict.keys.sorted { a, b in
            let la = (dict[a] ?? []).first?.updatedAt ?? ""
            let lb = (dict[b] ?? []).first?.updatedAt ?? ""
            return la > lb
        }
        return keys.map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Режим списка", selection: $segment) {
                    Text("Активные (\(store.activeItems.count))").tag(0)
                    Text("Архив (\(store.archivedItems.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.top, 6)

                if let err = store.errorText, !err.isEmpty, !store.activeItems.isEmpty {
                    HStack {
                        Text(err).font(.caption).foregroundStyle(.red).lineLimit(2)
                        Spacer()
                        Button("Повторить") { Task { await store.refresh() } }.font(.caption)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                }

                Group {
                    if groupByProject && !filtered.isEmpty {
                        List {
                            ForEach(projectGroups, id: \.0) { root, items in
                                Section(header: Text(items.first?.projectShortName ?? root), footer: Text(root)) {
                                    ForEach(items) { item in row(item) }
                                }
                            }
                        }
                        .listStyle(.plain)
                    } else if filtered.isEmpty && !store.loading {
                        emptyState
                    } else {
                        List {
                            ForEach(filtered) { item in row(item) }
                        }
                        .listStyle(.plain)
                    }
                }
                .refreshable { await store.refresh() }
            }
            .navigationTitle("Сессии")
            .searchable(text: $search, prompt: "Поиск сессий")
            .navigationDestination(for: String.self) { sid in
                let all = store.activeItems + store.archivedItems
                let found = all.first(where: { $0.id == sid })
                ChatView(sessionId: sid, api: store.api, title: found?.displayTitle ?? "Сессия")
                    .environmentObject(app)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("Группировать по проектам", isOn: $groupByProject)
                        Button { Task { await store.refresh(); app.loadWorkspaces() } } label: {
                            Label("Обновить список", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            let root = app.workspaceRoot.isEmpty ? "/home/den-nout" : app.workspaceRoot
                            Task {
                                if let sid = await store.create(in: root) { path.append(sid) }
                            }
                        } label: {
                            Label("В папке по умолчанию (\(URL(fileURLWithPath: app.workspaceRoot).lastPathComponent))", systemImage: "plus.bubble.fill")
                        }
                        if !app.workspaces.isEmpty {
                            Divider()
                            ForEach(app.workspaces) { w in
                                Button {
                                    Task {
                                        if let sid = await store.create(in: w.root) { path.append(sid) }
                                    }
                                } label: {
                                    Label(w.name, systemImage: "folder")
                                }
                            }
                        }
                    } label: {
                        if store.loading { ProgressView().scaleEffect(0.8) }
                        else { Image(systemName: "plus.bubble.fill") }
                    }
                    .disabled(store.loading)
                }
            }
            .alert("Переименовать сессию", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("Новое название", text: $renameText)
                Button("Сохранить") {
                    if let target = renameTarget {
                        let t = renameText
                        Task { _ = await store.rename(target, to: t) }
                    }
                    renameTarget = nil
                }
                Button("Отмена", role: .cancel) { renameTarget = nil }
            } message: {
                Text("Введите новое название чата")
            }
            .task {
                await store.refresh()
                app.loadWorkspaces()
                app.loadModels()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    if Task.isCancelled { break }
                    if selectedTab == 0 { await store.refresh() }
                }
            }
            .onAppear {
                Task { await store.refresh() }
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
                Button("Создать сессию") {
                    Task {
                        let root = app.workspaceRoot.isEmpty ? "/home/den-nout" : app.workspaceRoot
                        if let sid = await store.create(in: root) { path.append(sid) }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Brand.mint).foregroundStyle(Brand.ink).clipShape(Capsule())
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func row(_ item: SessionVM) -> some View {
        NavigationLink(value: item.id) {
            SessionRowView(item: item)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if segment == 0 {
                Button { store.archive(item) } label: {
                    Label("В архив", systemImage: "archivebox")
                }
                .tint(.indigo)
            } else {
                Button { store.restore(item) } label: {
                    Label("Вернуть", systemImage: "arrow.uturn.backward")
                }
                .tint(Brand.accent)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                renameTarget = item
                renameText = item.title.isEmpty ? item.displayTitle : item.title
            } label: {
                Label("Переименовать", systemImage: "pencil")
            }
            .tint(Brand.cyan)
        }
        .contextMenu {
            Button {
                renameTarget = item
                renameText = item.title.isEmpty ? item.displayTitle : item.title
            } label: { Label("Переименовать", systemImage: "pencil") }
            if segment == 0 {
                Button { store.archive(item) } label: { Label("В архив", systemImage: "archivebox") }
            } else {
                Button { store.restore(item) } label: { Label("Вернуть из архива", systemImage: "arrow.uturn.backward") }
            }
        }
    }
}

import SwiftUI

struct WorktreeRowVM: Identifiable {
    let id = UUID()
    let repoRoot: String
    let path: String
    let branch: String
    let head: String
}

struct WorktreesSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var items: [WorktreeRowVM] = []
    @State private var loading = true
    @State private var errorText = ""
    @State private var pendingRemove: WorktreeRowVM?
    @State private var removingPath = ""

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack { ProgressView(); Text("Ищу изолированные копии…").font(.subheadline).foregroundStyle(.secondary) }
                } else if items.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Изолированных копий пока нет").font(.headline)
                        Text("Когда ты включишь «Своя изолированная ветка (worktree)» при запуске задачи, копии проекта появятся в этом списке — отсюда их можно будет удалить одной кнопкой.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(items) { it in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(it.branch.isEmpty ? it.path : it.branch).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(it.path).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(2)
                            HStack {
                                Text("Репо: \(it.repoRoot)").font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                if removingPath == it.path {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Button(role: .destructive) { pendingRemove = it } label: {
                                        Label("Удалить", systemImage: "trash").font(.caption.weight(.semibold))
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if !errorText.isEmpty {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
            }
            .navigationTitle("Изолированные ветки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }.disabled(loading) }
            }
            .task { await load() }
            .alert("Удалить изолированную ветку?", isPresented: Binding<Bool>(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } })) {
                Button("Отмена", role: .cancel) { pendingRemove = nil }
                Button("Удалить", role: .destructive) {
                    if let it = pendingRemove { Task { await remove(it) } }
                    pendingRemove = nil
                }
            } message: {
                Text("Папка \(pendingRemove?.path ?? "") будет удалена с сервера. Убедись, что в этой копии сейчас не работает агентская сессия, а нужные правки уже сохранены или закоммичены. Основной проект не пострадает.")
            }
        }
    }

    private func load() async {
        loading = true
        errorText = ""
        if app.workspaces.isEmpty { app.loadWorkspaces() }
        var roots = app.workspaces.map { $0.root }.filter { !$0.isEmpty }
        if !app.workspaceRoot.isEmpty && !roots.contains(app.workspaceRoot) { roots.append(app.workspaceRoot) }
        if roots.isEmpty { roots = ["/home/denya"] }
        var out: [WorktreeRowVM] = []
        for r in roots.prefix(40) {
            if let list = try? await app.api.wtList(repoRoot: r) {
                for w in list where w.path != r && w.path.contains(".chdv-worktrees") {
                    out.append(WorktreeRowVM(repoRoot: r, path: w.path, branch: w.branch, head: w.head))
                }
            }
        }
        items = out
        loading = false
    }

    private func remove(_ it: WorktreeRowVM) async {
        removingPath = it.path
        errorText = ""
        do {
            try await app.api.wtRemove(worktreePath: it.path)
        } catch {
            errorText = error.localizedDescription
        }
        removingPath = ""
        await load()
    }
}

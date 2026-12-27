import SwiftUI

struct DiffFileSection: Identifiable {
    var id: String { path }
    let path: String
    let diffLines: [DiffLine]
    var additions: Int { diffLines.filter { $0.kind == .added }.count }
    var deletions: Int { diffLines.filter { $0.kind == .removed }.count }
}

enum DiffFileParser {
    static func split(_ diffText: String) -> [DiffFileSection] {
        var out: [DiffFileSection] = []
        var currentPath = ""
        var buffer: [String] = []
        func flush() {
            guard !currentPath.isEmpty else { return }
            out.append(DiffFileSection(path: currentPath, diffLines: DiffComputer.parseUnified(buffer.joined(separator: "\n"))))
        }
        for line in diffText.components(separatedBy: "\n") {
            if line.hasPrefix("diff --git ") {
                flush()
                buffer = [line]
                if let range = line.range(of: " b/") {
                    currentPath = String(line[range.upperBound...])
                } else {
                    currentPath = line
                }
            } else if !currentPath.isEmpty {
                buffer.append(line)
            }
        }
        flush()
        return out
    }
}

extension APIClient {
    func gitOverviewTools(repoRoot: String) async throws -> (isGit: Bool, branch: String, mode: String, diff: String, untracked: [String]) {
        let d = try await toolsRequest(path: "/git/overview", method: "POST", body: ["repo_root": repoRoot])
        let unt = (d["untracked"] as? [String]) ?? []
        return (d.b("is_git"), d.s("branch"), d.s("mode"), d.s("diff"), unt)
    }

    func fileAtHeadTools(repoRoot: String, relPath: String) async throws -> (exists: Bool, content: String) {
        let d = try await toolsRequest(path: "/git/file-at-head", method: "POST", body: ["repo_root": repoRoot, "rel_path": relPath])
        return (d.b("exists_in_head"), d.s("content"))
    }

    func globalPermissionMode() async throws -> String {
        let d = try await request(path: "/config", timeout: 20)
        return d.s("default_permission_mode", default: (d.b("yolo") ? "yolo" : "auto"))
    }

    func setGlobalPermissionMode(_ mode: String) async throws {
        _ = try await request(path: "/config", method: "POST", body: ["default_permission_mode": mode], timeout: 30)
    }

    func setSessionPermissionMode(sessionId: String, mode: String) async throws {
        _ = try await request(path: "/sessions/\(sessionId)/profile", method: "POST", body: ["agent_config": ["permission_mode": mode]], timeout: 30)
    }
}

struct ReviewChangesSheet: View {
    let sessionId: String
    let workspaceRoot: String
    let repoRoot: String

    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0

    @State private var loading = true
    @State private var isGit = false
    @State private var branch = ""
    @State private var mode = ""
    @State private var sections: [DiffFileSection] = []
    @State private var untracked: [String] = []
    @State private var comments: [String: String] = [:]
    @State private var infoMsg = ""
    @State private var busyAction = false

    @State private var commitText = ""
    @State private var prURL: URL?
    @State private var ciState = "none"
    @State private var ciLinks: [(name: String, url: URL)] = []

    @State private var restoreTarget: DiffFileSection?
    @State private var lineCommentTarget: String?
    @State private var lineCommentDraft = ""

    private var commentCount: Int { comments.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if loading {
                    ProgressView(tr("Загрузка изменений…", "Loading changes…")).padding()
                }
                ScrollView {
                    VStack(spacing: 12) {
                        if !infoMsg.isEmpty { infoBanner }
                        if !isGit && !loading { notGitCard }
                        if isGit {
                            summaryCard
                            if !comments.isEmpty { commentsCard }
                            ForEach(sections) { file in
                                fileCard(file)
                            }
                            if !untracked.isEmpty { untrackedCard }
                            if sections.isEmpty && untracked.isEmpty { cleanCard }
                        }
                    }
                    .padding(14)
                }
                actionPanel
            }
            .navigationTitle(tr("Проверка изменений", "Review changes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
            .task {
                await load()
                await loadCI()
            }
            .refreshable { await load() }
            .confirmationDialog("Откатить файл к версии HEAD?", isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } }), titleVisibility: .visible) {
                Button("Откатить файл", role: .destructive) {
                    if let f = restoreTarget { Task { await restoreFile(f) } }
                    restoreTarget = nil
                }
                Button("Отмена", role: .cancel) { restoreTarget = nil }
            } message: {
                Text(restoreTarget?.path ?? "")
            }
            .alert("Комментарий к строке", isPresented: Binding(get: { lineCommentTarget != nil }, set: { if !$0 { lineCommentTarget = nil } })) {
                TextField("Что исправить…", text: $lineCommentDraft)
                Button("Добавить") { saveLineComment() }
                Button("Отмена", role: .cancel) { lineCommentDraft = "" }
            }
        }
    }

    private var infoBanner: some View {
        HStack {
            Text(infoMsg).font(.caption).foregroundStyle(infoMsg.contains("Ошибка") || infoMsg.contains("не удал") ? Color.red : Brand.accent).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { infoMsg = "" } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.plain)
        }
        .padding(10).background(Color.secondary.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var notGitCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Папка проекта не является git-репозиторием — веточный diff недоступен.").font(.subheadline).foregroundStyle(.primary)
            Text("Историю правок файлов отдельных ходов можно посмотреть через кнопку «Изм.» (история ходов) в панели чата.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(14).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Ветка: \(branch.isEmpty ? "—" : branch)").font(.caption.weight(.semibold))
                Spacer()
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise").font(.caption) }.buttonStyle(.plain)
            }
            Text(mode == "branch_from_base" ? "Показаны изменения ветки от базовой точки и текущие незакоммиченные правки (режим Claude)." : "Текущая ветка основная — показаны только незакоммиченные правки.")
                .font(.caption2).foregroundStyle(.secondary)
            Text("Файлов в diff: \(sections.count) · Новых: \(untracked.count)")
                .font(.caption2).foregroundStyle(Brand.accent)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var commentsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Комментарии для агента (\(commentCount))").font(.caption.weight(.semibold))
            ForEach(Array(comments.keys.sorted()), id: \.self) { key in
                HStack(alignment: .top) {
                    Text(keyLabel(key)).font(.caption2).foregroundStyle(Brand.accent).frame(maxWidth: 110, alignment: .leading)
                    Text(comments[key] ?? "").font(.caption2).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { comments.removeValue(forKey: key) } label: { Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.accent.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func fileCard(_ file: DiffFileSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(file.path).font(.system(size: 12, weight: .semibold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Text("+\(file.additions)").font(.caption2).foregroundStyle(.green)
                Text("−\(file.deletions)").font(.caption2).foregroundStyle(.red)
            }
            HStack(spacing: 12) {
                Button { restoreTarget = file } label: { Label("Откатить", systemImage: "arrow.uturn.backward").font(.caption2) }.buttonStyle(.plain).foregroundStyle(.orange)
                Button { infoMsg = "Подсказка: нажмите на любую строку diff ниже, чтобы оставить комментарий именно к этой строке." } label: { Label("Как комментировать строку", systemImage: "text.bubble").font(.caption2) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            HStack {
                TextField("Комментарий ко всему файлу…", text: Binding(get: { comments["file:" + file.path] ?? "" }, set: { v in
                    let key = "file:" + file.path
                    if v.trimmingCharacters(in: .whitespaces).isEmpty { comments.removeValue(forKey: key) } else { comments[key] = v }
                }))
                .font(.caption).textFieldStyle(.roundedBorder)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(file.diffLines) { l in
                    Button { lineCommentTarget = file.path + "|" + String(l.id); lineCommentDraft = comments["line:" + file.path + ":" + String(l.id)] ?? "" } label: {
                        HStack(alignment: .top, spacing: 6) {
                            Text(String(format: "%3d", l.id)).font(.system(size: 9, design: .monospaced)).foregroundStyle(Color.secondary.opacity(0.6)).frame(width: 26, alignment: .trailing)
                            Text((l.kind == .added ? "+" : (l.kind == .removed ? "−" : " ")) + " " + l.text)
                                .font(.system(size: 10.5 * min(1.3, fontScale), design: .monospaced))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: true, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 4).padding(.vertical, 1.5)
                        .background(l.kind == .added ? Color.green.opacity(0.13) : (l.kind == .removed ? Color.red.opacity(0.13) : Color.clear))
                    }.buttonStyle(.plain)
                }
            }
            .background(Brand.codeBg)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var untrackedCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Новые файлы, ещё не добавленные в git (\(untracked.count))").font(.caption.weight(.semibold))
            ForEach(untracked.prefix(20), id: \.self) { p in
                Text("+ \(p)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.green).lineLimit(1)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var cleanCard: some View {
        Text("Незакоммиченных изменений в этой папке сейчас нет.").font(.caption).foregroundStyle(.secondary)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var actionPanel: some View {
        VStack(spacing: 8) {
            Button { Task { await sendCommentsToAgent() } } label: {
                HStack {
                    Image(systemName: "paperplane.fill")
                    Text(commentCount > 0 ? "Отправить правки агенту (\(commentCount))" : "Добавьте комментарии к строкам/файлам")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(commentCount > 0 ? Color.white : Color.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(commentCount > 0 ? Brand.accent : Color.secondary.opacity(0.15)).clipShape(RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).disabled(commentCount == 0 || busyAction)

            HStack(spacing: 6) {
                TextField("Коммит…", text: $commitText).font(.caption).textFieldStyle(.roundedBorder)
                Button("Commit") { Task { await doCommit() } }.font(.caption.weight(.semibold)).disabled(busyAction || commitText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            HStack(spacing: 10) {
                Button { Task { await doPush() } } label: {
                    Label("Пуш", systemImage: "arrow.up.circle").font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(Color.secondary.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).disabled(busyAction)

                Button { Task { await doPR() } } label: {
                    Label("Создать PR", systemImage: "arrow.triangle.pull").font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(Brand.accent.opacity(0.16)).foregroundStyle(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).disabled(busyAction)

                Button { Task { await loadCI() } } label: {
                    Text("CI").font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(ciColor.opacity(0.15)).foregroundStyle(ciColor).clipShape(RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
            }
            if let prURL {
                Link("Открыть созданный Pull Request ↗", destination: prURL).font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
            }
            Text(ciText).font(.caption2).foregroundStyle(ciColor).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color(UIColor.secondarySystemBackground))
        .overlay(Divider(), alignment: .top)
    }

    private var ciColor: Color {
        switch ciState {
        case "success": return .green
        case "failure": return .red
        case "running": return .orange
        default: return .secondary
        }
    }

    private var ciText: String {
        switch ciState {
        case "success": return "✓ Проверки GitHub CI прошли"
        case "failure": return "✗ Одна или несколько проверок GitHub CI упали"
        case "running": return "⏳ Проверки GitHub CI идут сейчас"
        default: return "CI: проверки для ветки не найдены или нет GitHub origin"
        }
    }

    private func keyLabel(_ key: String) -> String {
        if key.hasPrefix("file:") { return "Файл: " + String(key.dropFirst(5)) }
        let s = key.dropFirst(5)
        let parts = s.components(separatedBy: ":")
        if let last = parts.last, parts.count > 1 { return String(parts.dropLast().joined(separator: ":").suffix(18)) + ":\(last)" }
        return key
    }

    private func saveLineComment() {
        guard let target = lineCommentTarget else { return }
        let parts = target.components(separatedBy: "|")
        guard parts.count == 2 else { return }
        let key = "line:\(parts[0]):\(parts[1])"
        let t = lineCommentDraft.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { comments.removeValue(forKey: key) } else { comments[key] = t }
        lineCommentDraft = ""
    }

    private func load() async {
        do {
            let ov = try await app.api.gitOverviewTools(repoRoot: repoRoot)
            isGit = ov.isGit
            branch = ov.branch
            mode = ov.mode
            sections = ov.isGit ? DiffFileParser.split(ov.diff) : []
            untracked = ov.untracked
        } catch {
            infoMsg = "Ошибка чтения diff: \(error.localizedDescription)"
        }
        loading = false
    }

    private func loadCI() async {
        if let res = try? await app.api.ciStatusTools(repoRoot: repoRoot) {
            ciState = res.state
            ciLinks = res.runs.compactMap { r in guard let u = URL(string: r.url) else { return nil }; return (r.name, u) }
        }
    }

    private func doCommit() async {
        busyAction = true; defer { busyAction = false }
        do {
            let rev = try await app.api.gitCommitTools(repoRoot: repoRoot, message: commitText)
            commitText = ""
            infoMsg = "Создан коммит \(rev)"
            await load()
            await loadCI()
        } catch { infoMsg = "Ошибка коммита: \(error.localizedDescription)" }
    }

    private func doPush() async {
        busyAction = true; defer { busyAction = false }
        do {
            _ = try await app.api.gitPushTools(repoRoot: repoRoot)
            infoMsg = "Ветка отправлена (push выполнен)"
            await loadCI()
        } catch { infoMsg = "Ошибка push: \(error.localizedDescription)" }
    }

    private func doPR() async {
        busyAction = true; defer { busyAction = false }
        do {
            let title = commitText.trimmingCharacters(in: .whitespaces).isEmpty ? ("CHDV CLI задача — \(branch)") : commitText
            let res = try await app.api.openPRTools(repoRoot: repoRoot, title: title)
            if let u = URL(string: res.url) { prURL = u }
            infoMsg = "Pull Request создан (\(res.number))"
        } catch { infoMsg = "Ошибка создания PR: \(error.localizedDescription)" }
    }

    private func restoreFile(_ file: DiffFileSection) async {
        busyAction = true; defer { busyAction = false }
        do {
            let rel = relativePath(of: file.path)
            let head = try await app.api.fileAtHeadTools(repoRoot: repoRoot, relPath: rel)
            guard head.exists else { infoMsg = "Файл не входит в HEAD (новый) — авто-откат его не трогает."; return }
            let cur = try await app.api.fsRead(sessionId: sessionId, path: rel)
            try await app.api.saveWorkspaceFile(path: absPath(for: rel), content: head.content, originalContent: cur.content, isNew: false)
            infoMsg = "Файл восстановлен к версии HEAD: \(rel)"
            await load()
        } catch { infoMsg = "Ошибка отката файла: \(error.localizedDescription)" }
    }

    private func relativePath(of p: String) -> String {
        let root = workspaceRoot.hasSuffix("/") ? String(workspaceRoot.dropLast()) : workspaceRoot
        if p.hasPrefix(root + "/") { return String(p.dropFirst(root.count + 1)) }
        return p
    }

    private func absPath(for rel: String) -> String {
        if rel.hasPrefix("/") { return rel }
        let root = workspaceRoot.hasSuffix("/") ? String(workspaceRoot.dropLast()) : workspaceRoot
        return root + "/" + rel
    }

    private func sendCommentsToAgent() async {
        guard !comments.isEmpty else { return }
        var lines: [String] = ["Правки по результатам ревью кода:"]
        for key in comments.keys.sorted() {
            let label = keyLabel(key).replacingOccurrences(of: "Файл: ", with: "Файл ")
            lines.append("- \(label): \(comments[key] ?? "")")
        }
        busyAction = true; defer { busyAction = false }
        do {
            _ = try await app.api.sendPrompt(sessionId: sessionId, text: lines.joined(separator: "\n"), model: "", permissionMode: "", planMode: false, thinking: "", attachments: [])
            comments = [:]
            infoMsg = "Правки отправлены агенту в этот чат — вернитесь «Готово», чтобы следить за выполнением."
        } catch { infoMsg = "Ошибка отправки правок: \(error.localizedDescription)" }
    }
}

import SwiftUI
import UIKit

struct DiffLine: Identifiable {
    enum Kind { case context, added, removed }
    let id: Int
    let kind: Kind
    let text: String
}

enum DiffComputer {
    static func parseUnified(_ text: String) -> [DiffLine] {
        text.components(separatedBy: "\n").enumerated().map { i, line in
            let kind: DiffLine.Kind = (line.hasPrefix("+") && !line.hasPrefix("+++")) ? .added : ((line.hasPrefix("-") && !line.hasPrefix("---")) ? .removed : .context)
            return DiffLine(id: i, kind: kind, text: line)
        }
    }

    static func make(old: String, new: String) -> [DiffLine] {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        guard a.count * b.count <= 400_000 else {
            var out: [DiffLine] = []
            for (i, l) in a.enumerated() { out.append(DiffLine(id: i, kind: .removed, text: l)) }
            for (j, l) in b.enumerated() { out.append(DiffLine(id: 100000 + j, kind: .added, text: l)) }
            return out
        }
        var dp = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        if a.count > 1, b.count > 1 {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    if a[i] == b[j] { dp[i][j] = dp[i + 1][j + 1] + 1 }
                    else { dp[i][j] = max(dp[i + 1][j], dp[i][j + 1]) }
                }
            }
        }
        var out: [DiffLine] = []
        var i = 0, j = 0, id = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                out.append(DiffLine(id: id, kind: .context, text: a[i])); i += 1; j += 1
            } else if j < b.count, (i == a.count || dp[i][j + 1] >= dp[i + 1][j]) {
                out.append(DiffLine(id: id, kind: .added, text: b[j])); j += 1
            } else {
                out.append(DiffLine(id: id, kind: .removed, text: a[i])); i += 1
            }
            id += 1
        }
        return out
    }
}

struct DiffLinesView: View {
    let lines: [DiffLine]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { l in
                HStack(alignment: .top, spacing: 6) {
                    Text(l.kind == .added ? "+" : (l.kind == .removed ? "−" : " "))
                        .font(.system(size: 11, design: .monospaced).weight(.bold))
                        .foregroundStyle(l.kind == .added ? Color.green : (l.kind == .removed ? Color.red : Color.secondary))
                    Text(l.text.isEmpty ? " " : l.text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8).padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(l.kind == .added ? Color.green.opacity(0.14) : (l.kind == .removed ? Color.red.opacity(0.14) : Color.clear))
            }
        }
        .padding(.vertical, 4)
        .background(Brand.codeBg)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct SimpleDiffSheet: View {
    let title: String
    let oldText: String
    let newText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                DiffLinesView(lines: DiffComputer.make(old: oldText, new: newText)).padding(12)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
        }
    }
}

struct FileHistoryDiffView: View {
    let api: APIClient
    let sessionId: String
    let turnNumber: Int
    let filePath: String
    @State private var content: (String, String)?
    @State private var loading = true
    @State private var err: String?

    var body: some View {
        VStack {
            if loading { ProgressView().padding() }
            if let err { Text(err).foregroundStyle(.red).font(.caption).padding() }
            if let (a, b) = content {
                ScrollView([.horizontal, .vertical]) {
                    DiffLinesView(lines: DiffComputer.make(old: a, new: b))
                        .frame(minWidth: UIScreen.main.bounds.width - 24)
                        .padding(8)
                }
            }
        }
        .navigationTitle(URL(fileURLWithPath: filePath).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            loading = true
            do {
                async let oldC = api.fileContentAt(sessionId: sessionId, turnNumber: turnNumber, path: filePath, phase: "start")
                async let newC = api.fileContentAt(sessionId: sessionId, turnNumber: turnNumber, path: filePath, phase: "end")
                content = try await (oldC, newC)
            } catch { err = error.localizedDescription }
            loading = false
        }
    }
}

struct TurnChangesSheet: View {
    let api: APIClient
    let sessionId: String
    let turnOptions: [(number: Int, label: String)]
    @State private var selectedTurn: Int = -1
    @State private var changes: [FileChangeInfo] = []
    @State private var loading = false
    @State private var info: String = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Ход агента") {
                    Picker("Выберите ход", selection: $selectedTurn) {
                        ForEach(turnOptions, id: \.number) { opt in
                            Text(opt.label).tag(opt.number)
                        }
                    }
                    .onChange(of: selectedTurn) { _, _ in Task { await load() } }
                }
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if !info.isEmpty && !loading {
                    Text(info).font(.caption).foregroundStyle(.secondary)
                }
                Section("Изменённые файлы (\(changes.count))") {
                    ForEach(changes) { c in
                        NavigationLink {
                            FileHistoryDiffView(api: api, sessionId: sessionId, turnNumber: selectedTurn, filePath: c.path)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.path).font(.caption).foregroundStyle(.primary).lineLimit(2)
                                HStack(spacing: 10) {
                                    Text(c.status).font(.caption2).foregroundStyle(Brand.cyan)
                                    Text("+\(c.additions)").font(.caption2).foregroundStyle(.green)
                                    Text("−\(c.deletions)").font(.caption2).foregroundStyle(.red)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Изменения по ходам")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
            .task {
                if selectedTurn == -1 { selectedTurn = turnOptions.last?.number ?? 0 }
                await load()
            }
        }
    }

    private func load() async {
        guard selectedTurn >= 0 else { return }
        loading = true
        info = ""
        defer { loading = false }
        do {
            let res = try await api.fileChanges(sessionId: sessionId, turnNumber: selectedTurn)
            changes = res.changes
            if !res.recorded { info = "Для этого хода контрольные точки файлов не записаны (команды Bash не попадают в историю)." }
            else if res.changes.isEmpty { info = "В этом ходе файлы не менялись." }
        } catch {
            changes = []
            info = error.localizedDescription
        }
    }
}

struct FileContentView: View {
    let api: APIClient
    let sessionId: String
    let workspaceRoot: String
    let relPath: String
    @State private var text = ""
    @State private var original = ""
    @State private var editing = false
    @State private var saving = false
    @State private var message = ""
    @State private var loaded = false
    @State private var previewImage: UIImage?

    private var isImageFile: Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains((relPath as NSString).pathExtension.lowercased())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isImageFile {
                if let previewImage {
                    ScrollView([.horizontal, .vertical]) { Image(uiImage: previewImage).resizable().scaledToFit().padding(8) }
                } else { ProgressView().padding() }
            } else {
                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .background(Brand.codeBg)
                    .padding(6)
                    .disabled(!editing)
                if !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(message.contains("Сохранено") ? Brand.mint : Color.orange).padding(.horizontal)
                }
            }
        }
        .navigationTitle((relPath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if isImageFile {
                    Button { downloadOriginal() } label: { Image(systemName: "square.and.arrow.up") }
                } else if editing {
                    Button { Task { await save() } } label: { if saving { ProgressView().scaleEffect(0.7) } else { Text(tr("Сохранить", "Save")) } }
                        .disabled(saving)
                    Button("Отмена") { text = original; editing = false }
                } else {
                    Button("Изменить") { editing = true }.disabled(!loaded)
                }
            }
        }
        .task { await load() }
    }

    private var absPath: String {
        if relPath.hasPrefix("/") { return relPath }
        let root = workspaceRoot.hasSuffix("/") ? String(workspaceRoot.dropLast()) : workspaceRoot
        return root + "/" + relPath
    }

    private func load() async {
        do {
            if isImageFile {
                let (d, _) = try await api.workspaceFileDownload(sessionId: sessionId, relativePath: relPath)
                previewImage = UIImage(data: d)
                loaded = previewImage != nil
            } else {
                let res = try await api.fsRead(sessionId: sessionId, path: relPath)
                text = res.content
                original = res.content
                loaded = true
                if res.truncated { message = "Файл показан не целиком (первые 3 МБ)." }
            }
        } catch {
            message = "Не удалось открыть файл: \(error.localizedDescription)"
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            try await api.saveWorkspaceFile(path: absPath, content: text, originalContent: original, isNew: false)
            original = text
            editing = false
            message = "Сохранено"
            DiagLog.add("файл сохранён через приложение: \(absPath)")
        } catch {
            message = "Ошибка сохранения: \(error.localizedDescription) (если файл менялся агентом — обновите его)"
        }
    }

    private func downloadOriginal() {
        Task {
            if let (d, _) = try? await api.workspaceFileDownload(sessionId: sessionId, relativePath: relPath) {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent((relPath as NSString).lastPathComponent)
                try? d.write(to: url)
                QuickLookPresenter.present(url: url)
            }
        }
    }
}

struct FileFolderView: View {
    let api: APIClient
    let sessionId: String
    let workspaceRoot: String
    let folderPath: String

    @State private var entries: [FsEntryInfo] = []
    @State private var loading = false
    @State private var errorText = ""
    @State private var newFileName: String?
    @State private var creatingText = ""

    var body: some View {
        List {
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            if !errorText.isEmpty { Text(errorText).font(.caption).foregroundStyle(.orange) }
            Section {
                ForEach(entries) { e in
                    if e.isDir {
                        NavigationLink(value: e.path) {
                            Label(e.name, systemImage: "folder.fill").foregroundStyle(.primary)
                        }
                    } else {
                        NavigationLink(value: "file:\(e.path)") {
                            HStack {
                                Image(systemName: iconName(e)).foregroundStyle(Brand.cyan).frame(width: 20)
                                Text(e.name).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                                Spacer()
                                if !e.gitStatus.isEmpty {
                                    Text(e.gitStatus).font(.caption2).foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }
            } footer: {
                Text("Файлы открываются как текст с возможностью редактирования. Изменения сохраняются прямо в проект на сервере.")
                    .font(.caption2)
            }
        }
        .listStyle(.plain)
        .navigationTitle(folderPath == "." ? "Проект" : URL(fileURLWithPath: folderPath).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: String.self) { route in
            if route.hasPrefix("file:") {
                FileContentView(api: api, sessionId: sessionId, workspaceRoot: workspaceRoot,
                                relPath: String(route.dropFirst(5)))
            } else {
                FileFolderView(api: api, sessionId: sessionId, workspaceRoot: workspaceRoot, folderPath: route)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newFileName = "" } label: { Label("Новый текстовый файл", systemImage: "doc.badge.plus") }
                    Button { Task { await load() } } label: { Label("Обновить", systemImage: "arrow.clockwise") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .alert("Имя нового файла", isPresented: Binding(get: { newFileName != nil }, set: { if !$0 { newFileName = nil } })) {
            TextField("file.txt", text: Binding(get: { newFileName ?? "" }, set: { newFileName = $0 }))
            Button("Создать") { Task { await createFile() } }
            Button("Отмена", role: .cancel) { newFileName = nil }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func iconName(_ e: FsEntryInfo) -> String {
        let ext = (e.name as NSString).pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp"].contains(ext) { return "photo" }
        if ["swift", "py", "js", "ts", "c", "cpp", "go", "rs", "sh"].contains(ext) { return "chevron.left.forwardslash.chevron.right" }
        return "doc.text"
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let list = try await api.fsList(sessionId: sessionId, path: folderPath)
            entries = list.sorted { $0.isDir != $1.isDir ? $0.isDir : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            errorText = ""
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func createFile() async {
        guard let name = newFileName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        let root = workspaceRoot.hasSuffix("/") ? String(workspaceRoot.dropLast()) : workspaceRoot
        let cleanRel = (folderPath == "." ? "" : folderPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/") + name
        let absTarget = (cleanRel.hasPrefix("/") ? "" : root + "/") + cleanRel
        do {
            try await api.saveWorkspaceFile(path: absTarget, content: "", originalContent: nil, isNew: true)
            await load()
        } catch {
            errorText = "Не удалось создать файл: \(error.localizedDescription)"
        }
    }
}

struct GitProjectSheet: View {
    let api: APIClient
    let sessionId: String
    @State private var statusText = ""
    @State private var diffText = ""
    @State private var loading = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if loading { ProgressView().padding() }
                    GroupBox("Git-статус репозитория") {
                        Text(statusText.isEmpty ? "Загрузка…" : statusText)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    GroupBox("Diff рабочей папки") {
                        if diffText.isEmpty { Text("Нет diff или нет данных").font(.caption).foregroundStyle(.secondary) }
                        else { DiffLinesView(lines: DiffComputer.parseUnified(diffText)) }
                    }
                    GroupBox("Командная строка через агента") {
                        Text("Прямой PTY-консоли у серверного API нет. Чтобы выполнить shell-команду, отправьте её агенту одной кнопкой ниже — он выполнит команду инструментом Bash и вернёт вывод в чат.")
                            .font(.caption2).foregroundStyle(.secondary)
                        Button("Закрыть и вставить команду в чат") { dismiss() }
                    }
                }
                .padding(12)
            }
            .navigationTitle("Git и проект")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        statusText = (try? await api.gitInfo(sessionId: sessionId, diff: false)) ?? "Git-статус недоступен (папка не git-репозиторий или команда отклонена сервером)."
        diffText = (try? await api.gitInfo(sessionId: sessionId, diff: true)) ?? ""
    }
}

import SwiftUI

struct NewTaskSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var onCreated: (String) -> Void

    @State private var workspaceRoot = ""
    @State private var useWorktree = false
    @State private var branchSlug = ""
    @State private var envId = "local"
    @State private var envCwd = ""
    @State private var envList: [(id: String, type: String, status: String)] = []
    @State private var taskText = ""
    @State private var busy = false
    @State private var stepText = ""
    @State private var errorText = ""

    private var isLocalEnv: Bool { envId.isEmpty || envId == "local" }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(tr("Проект", "Project"))) {
                    if !app.workspaces.isEmpty {
                        Picker(tr("Выбрать проект", "Pick project"), selection: $workspaceRoot) {
                            ForEach(app.workspaces) { w in
                                Text("\(w.name)").tag(w.root)
                            }
                            if !app.workspaces.contains(where: { $0.root == workspaceRoot }) {
                                Text(workspaceRoot).tag(workspaceRoot)
                            }
                        }
                    }
                    TextField(tr("Путь к папке", "Folder path"), text: $workspaceRoot)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).font(.caption)
                }

                Section(header: Text("Где работает задача"), footer: Text("Сервер — домашний сервер (/home/denya). Ноутбук — твой Linux-ноутбук (папка /home/den-nout). VPS — внешний сервер reserv (папка /root, приложение chdv-cli уже установлено). Модель думает на основном сервере, а команды и файлы агента выполняются на выбранной машине.")) {
                    Picker("Среда", selection: $envId) {
                        Text("Сервер").tag("local")
                        Text("Ноутбук").tag("laptop")
                        Text("VPS").tag("vps")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: envId) { _, newVal in
                        envCwd = APIClient.defaultEnvCwd(newVal)
                    }
                    if !isLocalEnv {
                        TextField("Рабочая папка на выбранной машине", text: $envCwd)
                            .autocorrectionDisabled().textInputAutocapitalization(.never).font(.caption)
                    }
                }

                Section(header: Text("Изоляция задачи (git worktree)"), footer: Text(worktreeFooter)) {
                    Toggle("Своя изолированная ветка (worktree)", isOn: $useWorktree)
                        .disabled(!isLocalEnv)
                    if useWorktree && isLocalEnv {
                        TextField("Суффикс ветки латиницей (необязательно)", text: $branchSlug)
                            .autocorrectionDisabled().textInputAutocapitalization(.never).font(.caption)
                    }
                    NavigationLink("Управление изолированными копиями…") {
                        WorktreesSheet().environmentObject(app)
                    }
                    .font(.caption)
                }

                Section(header: Text("Первая задача (необязательно)")) {
                    TextEditor(text: $taskText)
                        .frame(minHeight: 72)
                        .font(.body)
                }

                if busy {
                    HStack { ProgressView().scaleEffect(0.8); Text(stepText).font(.caption) }
                }
                if !errorText.isEmpty {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
            }
            .navigationTitle(tr("Новая задача", "New task"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Запустить") { Task { await launch() } }.disabled(busy || workspaceRoot.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .task {
                if workspaceRoot.isEmpty {
                    workspaceRoot = app.workspaceRoot.isEmpty ? "/home/denya" : app.workspaceRoot
                }
                if envCwd.isEmpty { envCwd = APIClient.defaultEnvCwd(envId) }
                if app.workspaces.isEmpty { app.loadWorkspaces() }
                await loadEnvs()
            }
        }
    }

    private var worktreeFooter: String {
        if !isLocalEnv { return "Worktree создаётся на локальном git-репозитории сервера — выберите среду «Этот сервер»." }
        return useWorktree ? "Сессия откроется в отдельной папке-копии с новой веткой chdv/... — параллельные задачи не перепишут друг другу файлы." : "Общая папка: агент работает прямо в основном проекте (при параллельных задачах правки могут пересекаться)."
    }

    private func loadEnvs() async {
        let sessions = (try? await app.api.sessions(archived: false)) ?? []
        if let first = sessions.first, let list = try? await app.api.listEnvironmentsFor(sessionId: first.id) {
            envList = list
        }
    }

    private func makeSlug() -> String {
        let raw = branchSlug.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return "task-\(Int(Date().timeIntervalSince1970) % 1000000)" }
        let lower = raw.lowercased()
        let cleaned = lower.map { ch -> Character in (ch.isLetter || ch.isNumber) && ch.isASCII ? ch : "-" }
        let s = String(cleaned).replacingOccurrences(of: "--", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return s.isEmpty ? "task-\(Int(Date().timeIntervalSince1970) % 1000000)" : String(s.prefix(40))
    }

    private func launch() async {
        busy = true
        errorText = ""
        defer { busy = false }
        do {
            var targetRoot = workspaceRoot.trimmingCharacters(in: .whitespaces)
            if useWorktree && isLocalEnv {
                stepText = "Создаю изолированную ветку и worktree…"
                let wt = try await app.api.wtCreate(repoRoot: targetRoot, slug: makeSlug())
                targetRoot = wt.path
            }
            stepText = "Создаю сессию…"
            let sid = try await app.api.createSessionExtended(workspaceRoot: targetRoot, environmentId: isLocalEnv ? "local" : envId, environmentCwd: envCwd)
            await app.api.tagSessionIOS(sessionId: sid, maxNotify: app.maxNotifyEnabled)

            let prompt = taskText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !prompt.isEmpty {
                stepText = "Отправляю первую задачу агенту…"
                _ = try await app.api.sendPrompt(sessionId: sid, text: prompt, model: app.selectedModel, permissionMode: app.permissionMode, planMode: app.planMode, thinking: app.thinkingLevel, attachments: [])
            }
            stepText = ""
            let callback = onCreated
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { callback(sid) }
        } catch {
            errorText = error.localizedDescription
            stepText = ""
        }
    }
}

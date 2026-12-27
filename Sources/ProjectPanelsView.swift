import SwiftUI

struct TodoEntry: Identifiable {
    let id = UUID()
    let title: String
    let status: String
}

struct TasksAndAgentsSheet: View {
    let items: [ChatItem]
    @Environment(\.dismiss) private var dismiss
    @State private var openAgents: Set<String> = []

    private var todos: [TodoEntry] {
        let toolItems = items.filter { $0.kind == .tool }
        let todoTool = toolItems.last(where: { $0.toolName.lowercased().contains("todo") })
        guard let raw = todoTool?.inputDict["todos"] as? [[String: Any]] ?? todoTool?.inputDict["items"] as? [[String: Any]] else { return [] }
        return raw.map { d in
            let t = d.s("content", default: d.s("title", default: d.s("task", default: d.s("text"))))
            return TodoEntry(title: t, status: d.s("status", default: "pending"))
        }
    }

    private var agentCalls: [ChatItem] {
        items.filter { it in
            guard it.kind == .tool else { return false }
            let n = it.toolName.lowercased()
            return n.contains("agent") || n == "task" || n.contains("swarm") || n.contains("spawn")
        }.reversed()
    }

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("План задач агента (\(todos.count))")) {
                    if todos.isEmpty {
                        Text("Агент ещё не создавал список задач (TodoWrite) в этой сессии. Как только он заведёт план, он появится здесь.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(todos) { t in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: icon(t.status))
                                    .foregroundStyle(color(t.status))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title.isEmpty ? "Задача" : t.title).font(.subheadline).foregroundStyle(.primary)
                                    Text(statusLabel(t.status)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section(header: Text("Подагенты и задачи-делегаты (\(agentCalls.count))")) {
                    if agentCalls.isEmpty {
                        Text("В текущей истории нет вызовов подагентов (Agent/Task/AgentSwarm).")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(agentCalls) { a in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: a.isError ? "xmark.circle.fill" : (a.isRunning ? "gearshape.2" : "checkmark.circle.fill"))
                                        .foregroundStyle(a.isError ? Color.red : (a.isRunning ? Brand.cyan : .green))
                                    Text(a.toolName).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(a.isRunning ? "В работе" : (a.isError ? "Ошибка" : "Готово")).font(.caption2).foregroundStyle(.secondary)
                                }
                                if !a.inputSummary.isEmpty {
                                    Text(a.toolPreview).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                                }
                                Button(openAgents.contains(a.id) ? "Скрыть результат" : "Показать результат") {
                                    if openAgents.contains(a.id) { openAgents.remove(a.id) } else { openAgents.insert(a.id) }
                                }.font(.caption2)
                                if openAgents.contains(a.id) {
                                    CodeBlockView(code: String(a.output.prefix(12000)))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("План и подагенты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
        }
    }

    private func icon(_ s: String) -> String {
        switch s {
        case "completed", "done": return "checkmark.circle.fill"
        case "in_progress", "running": return "circle.lefthalf.filled"
        default: return "circle"
        }
    }
    private func color(_ s: String) -> Color {
        switch s {
        case "completed", "done": return Brand.mint
        case "in_progress", "running": return Brand.cyan
        default: return .secondary
        }
    }
    private func statusLabel(_ s: String) -> String {
        switch s {
        case "completed", "done": return "Выполнено"
        case "in_progress", "running": return "В работе"
        default: return "Ожидает"
        }
    }
}

struct GoalAndToolsSheet: View {
    let sessionId: String
    let api: APIClient
    @Environment(\.dismiss) private var dismiss
    @State private var extras = PromptExtras()
    @State private var toolsList: [ToolInfo] = []
    @State private var loadingTools = false
    @State private var toolSearch = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Режим цели (Goal mode)"), footer: Text("Цель и управление (пауза/возобновление/отмена) прикрепляются к следующему отправляемому вами сообщению. После отправки очистите поля, если цель уже задана.")) {
                    TextField("Описание цели (goal_objective)", text: $extras.goalObjective, axis: .vertical)
                        .lineLimit(2...5)
                    Picker("Управление целью (goal_control)", selection: $extras.goalControl) {
                        Text("Не передавать").tag("")
                        Text("Пауза (pause)").tag("pause")
                        Text("Возобновить (resume)").tag("resume")
                        Text("Отменить (cancel)").tag("cancel")
                    }
                }

                Section(header: Text("Рой и выбор агента")) {
                    Toggle("Режим роя субагентов (swarm_mode)", isOn: $extras.swarmMode)
                    TextField("ID субагента для запроса (agent_id, необязательно)", text: $extras.agentId)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).font(.caption)
                }

                Section(header: Text("Отключённые для следующего запроса инструменты (\(extras.disabledTools.count))")) {
                    if loadingTools { ProgressView() }
                    if !toolsList.isEmpty {
                        TextField("Поиск инструмента", text: $toolSearch).font(.caption)
                    }
                    ForEach(filteredTools) { t in
                        let disabled = extras.disabledTools.contains(t.name)
                        Button {
                            if disabled { extras.disabledTools.removeAll { $0 == t.name } }
                            else { extras.disabledTools.append(t.name) }
                        } label: {
                            HStack {
                                Image(systemName: disabled ? "xmark.square.fill" : "checkmark.square").foregroundStyle(disabled ? Color.red : Brand.mint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.name).font(.caption.weight(.medium)).foregroundStyle(.primary)
                                    Text(t.description).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                }

                Section {
                    Button("Сохранить настройки") {
                        extras.save(sessionId: sessionId)
                        dismiss()
                    }
                    Button("Сбросить все доп. параметры", role: .destructive) {
                        extras = PromptExtras()
                        extras.save(sessionId: sessionId)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Цель, рой и инструменты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("Сохранить", "Save")) { extras.save(sessionId: sessionId); dismiss() }
                }
            }
            .onAppear {
                extras = PromptExtras.load(sessionId: sessionId)
                loadTools()
            }
        }
    }

    private var filteredTools: [ToolInfo] {
        let q = toolSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(toolsList.prefix(120)) }
        return Array(toolsList.filter { $0.name.lowercased().contains(q) }.prefix(120))
    }

    private func loadTools() {
        loadingTools = true
        Task {
            defer { loadingTools = false }
            if let list = try? await api.tools(sessionId: sessionId) { toolsList = list }
        }
    }
}

import SwiftUI

struct QuickTaskTemplate: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var prompt: String
    var folder: String
}

enum FeatureLogic {
    static func decodeTemplates(_ raw: String?) -> [QuickTaskTemplate] {
        guard let raw, let data = raw.data(using: .utf8),
              let arr = try? JSONDecoder().decode([QuickTaskTemplate].self, from: data) else {
            return [
                QuickTaskTemplate(title: "Статус сервера", prompt: "Проверь состояние сервера: нагрузка CPU, память, диски и ключевые службы. Коротко доложи, всё ли в норме.", folder: "/home/denya"),
                QuickTaskTemplate(title: "Баланс провайдеров", prompt: "Проверь актуальный остаток токенов на всех провайдерах и расход за сегодня. Дай компактную сводку без раскрытия ключей.", folder: "/home/denya"),
                QuickTaskTemplate(title: "Проверить диски", prompt: "Проверь свободное место на всех дисках сервера и размер каталогов бэкапов и кэша миниатюр облака. Скажи, нет ли риска переполнения.", folder: "/home/denya")
            ]
        }
        return arr
    }

    static func encodeTemplates(_ list: [QuickTaskTemplate]) -> String {
        guard let data = try? JSONEncoder().encode(list) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    static func contextGroupLabel(_ role: String) -> String {
        switch role {
        case "system": return "Системный промпт"
        case "definition": return "Описания инструментов"
        case "user": return "Твои сообщения"
        case "assistant": return "Ответы и мысли модели"
        case "tool": return "Вывод команд и файлов"
        case "reminder": return "Системные напоминания"
        case "skill": return "Навыки (скиллы)"
        default: return role.isEmpty ? "Прочее" : role
        }
    }
}

struct QuickTemplatesSection: View {
    @EnvironmentObject var app: AppState
    @AppStorage("chdv.quickTemplatesJSON") private var rawJSON: String = ""
    @State private var templates: [QuickTaskTemplate] = []
    @State private var editing: QuickTaskTemplate?
    @State private var showAdd = false
    @State private var runningId: UUID?
    @State private var statusText = ""
    @State private var statusIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Шаблоны задач", systemImage: "bolt.square.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Spacer()
                Button {
                    showAdd = true
                } label: {
                    Label("Добавить", systemImage: "plus").font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
                }
                .buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(templates) { t in
                        Button {
                            Task { await run(t) }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    if runningId == t.id { ProgressView().scaleEffect(0.7) } else { Image(systemName: "play.circle.fill").font(.caption).foregroundStyle(Brand.accent) }
                                    Text(t.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                }
                                Text(t.prompt).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .frame(width: 205, alignment: .leading)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(UIColor.secondarySystemBackground)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.accent.opacity(0.22), lineWidth: 1)))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editing = t } label: { Label("Изменить", systemImage: "pencil") }
                            Button(role: .destructive) { remove(t) } label: { Label("Удалить шаблон", systemImage: "trash") }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            if !statusText.isEmpty {
                Text(statusText).font(.caption2).foregroundStyle(statusIsError ? Color.red : Brand.accent)
            }
            Text("Тап — запускает задачу в 1 касание. Долгое нажатие — изменить или удалить.").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemBackground).opacity(0.6)).clipShape(RoundedRectangle(cornerRadius: 16))
        .onAppear {
            templates = FeatureLogic.decodeTemplates(rawJSON.isEmpty ? nil : rawJSON)
            if rawJSON.isEmpty { rawJSON = FeatureLogic.encodeTemplates(templates) }
        }
        .sheet(isPresented: $showAdd) {
            QuickTemplateEditView(initial: nil) { saved in
                var arr = templates
                arr.append(saved)
                templates = arr
                rawJSON = FeatureLogic.encodeTemplates(arr)
            }
        }
        .sheet(item: $editing) { item in
            QuickTemplateEditView(initial: item) { saved in
                var arr = templates
                if let i = arr.firstIndex(where: { $0.id == item.id }) { arr[i] = saved } else { arr.append(saved) }
                templates = arr
                rawJSON = FeatureLogic.encodeTemplates(arr)
            }
        }
    }

    private func remove(_ t: QuickTaskTemplate) {
        let arr = templates.filter { $0.id != t.id }
        templates = arr
        rawJSON = FeatureLogic.encodeTemplates(arr)
    }

    private func run(_ t: QuickTaskTemplate) async {
        if runningId != nil { return }
        runningId = t.id
        statusText = "Запускаю «\(t.title)»…"
        statusIsError = false
        do {
            let folder = t.folder.trimmingCharacters(in: .whitespaces).isEmpty ? "/home/denya" : t.folder.trimmingCharacters(in: .whitespaces)
            let sid = try await app.api.createSessionExtended(workspaceRoot: folder)
            await app.api.tagSessionIOS(sessionId: sid, maxNotify: app.maxNotifyEnabled)
            _ = try await app.api.sendPrompt(sessionId: sid, text: t.prompt, model: app.selectedModel, permissionMode: app.permissionMode, planMode: false, thinking: app.thinkingLevel, attachments: [])
            runningId = nil
            statusText = "Запущено — открываю чат…"
            app.requestedSessionID = sid
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { statusText = "" }
        } catch {
            runningId = nil
            statusIsError = true
            statusText = error.localizedDescription
        }
    }
}

struct QuickTemplateEditView: View {
    @Environment(\.dismiss) var dismiss
    var initial: QuickTaskTemplate?
    var onSave: (QuickTaskTemplate) -> Void
    @State private var title = ""
    @State private var prompt = ""
    @State private var folder = "/home/denya"

    var body: some View {
        NavigationStack {
            Form {
                Section("Название карточки") { TextField("Например: Проверка бэкапов", text: $title) }
                Section("Запрос агенту (запускается сразу)") { TextEditor(text: $prompt).frame(minHeight: 110) }
                Section("Рабочая папка на сервере") { TextField("/home/denya", text: $folder).autocorrectionDisabled().textInputAutocapitalization(.never).font(.footnote.monospaced()) }
            }
            .navigationTitle(initial == nil ? "Новый шаблон" : "Правка шаблона")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        var t = initial ?? QuickTaskTemplate(title: "", prompt: "", folder: "")
                        t.title = title.trimmingCharacters(in: .whitespaces)
                        t.prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        t.folder = folder.trimmingCharacters(in: .whitespaces)
                        onSave(t)
                        dismiss()
                    }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let i = initial { title = i.title; prompt = i.prompt; folder = i.folder }
            }
        }
    }
}

struct ServerHealthCard: View {
    let api: APIClient
    @State private var health: ServerHealthSummary?
    @State private var expanded = false
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(allOk ? Color.green : Color.orange).frame(width: 8, height: 8)
                Text("Здоровье сервера").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Spacer()
                if let h = health {
                    Text("CPU \(String(format: "%.1f", h.load.first ?? 0)) · RAM \(ramShort(h))")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if loading { ProgressView().scaleEffect(0.7) }
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            if let h = health {
                let critical = h.disks.map { $0.usedPct }.max() ?? 0
                ProgressView(value: Double(critical), total: 100).tint(critical > 85 ? Color.red : Brand.accent)
                HStack {
                    Text("Макс. заполнение диска: \(critical)%").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("Служб активно: \(h.services.filter { $0.active }.count)/\(h.services.count)").font(.caption2).foregroundStyle(.secondary)
                }
                if expanded {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Память: доступно \(h.memAvailMB) из \(h.memTotalMB) МБ · swap занято \(h.swapTotalMB - h.swapFreeMB) из \(h.swapTotalMB) МБ").font(.caption2).foregroundStyle(.secondary)
                        ForEach(h.disks, id: \.path) { d in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack { Text(d.label).font(.caption.weight(.medium)).foregroundStyle(.primary); Spacer(); Text("своб. \(String(format: "%.1f", d.freeGB)) / \(String(format: "%.0f", d.totalGB)) ГБ").font(.caption2).foregroundStyle(.secondary) }
                                ProgressView(value: Double(d.usedPct), total: 100).tint(d.usedPct > 85 ? Color.red : Brand.accent)
                            }
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], spacing: 6) {
                            ForEach(h.services) { s in
                                HStack(spacing: 5) {
                                    Circle().fill(s.active ? Color.green : Color.red).frame(width: 6, height: 6)
                                    Text(shortService(s.name)).font(.caption2).foregroundStyle(.primary).lineLimit(1)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.08)).clipShape(Capsule())
                            }
                        }
                        Text("Аптайм: \(uptimeText(h.uptimeSec)) · нагрузка 1/5/15 мин: \(h.load.map { String(format: "%.2f", $0) }.joined(separator: " / "))").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } }
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await load()
            }
        }
    }

    private var allOk: Bool {
        guard let h = health else { return true }
        return h.services.allSatisfy { $0.active } && (h.disks.map { $0.usedPct }.max() ?? 0) < 90
    }

    private func ramShort(_ h: ServerHealthSummary) -> String {
        String(format: "%.1f/%.1f ГБ", Double(h.memTotalMB - h.memAvailMB) / 1024, Double(h.memTotalMB) / 1024)
    }

    private func shortService(_ s: String) -> String {
        s.replacingOccurrences(of: "chdv-", with: "").replacingOccurrences(of: ".service", with: "")
    }

    private func uptimeText(_ sec: Int) -> String {
        let days = sec / 86400, hours = (sec % 86400) / 3600
        return days > 0 ? "\(days) дн \(hours) ч" : "\(hours) ч"
    }

    private func load() async {
        loading = true
        health = try? await api.serverHealth()
        loading = false
    }
}

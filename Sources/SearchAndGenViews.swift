import SwiftUI

struct StudioChatPickerSheet: View {
    let job: StudioJobVM
    let onSend: (String, String) async -> (Bool, String)

    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [SessionVM] = []
    @State private var loading = true
    @State private var search = ""
    @State private var selectedId: String? = nil
    @State private var text = ""
    @State private var sending = false
    @State private var resultMsg = ""
    @State private var lastOk = false
    @State private var sentSid: String?

    private var filtered: [SessionVM] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sessions }
        return sessions.filter { $0.displayTitle.lowercased().contains(q) || $0.lastPrompt.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let sid = sentSid, lastOk {
                    Section {
                        Text(resultMsg).foregroundStyle(Brand.accent).font(.subheadline.weight(.medium))
                        HStack(spacing: 14) {
                            Button("Открыть этот чат") {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    app.requestedSessionID = sid
                                }
                            }.font(.subheadline.weight(.semibold))
                            Button("Закрыть") { dismiss() }.font(.subheadline)
                        }
                    }
                }
                Section("Куда отправить результат") {
                    TextEditor(text: $text).frame(minHeight: 56).overlay(alignment: .topLeading) {
                        if text.isEmpty { Text("Подпись или задание для чата (необязательно)…").foregroundStyle(.secondary).font(.caption).padding(.top, 8).allowsHitTesting(false) }
                    }
                    if sending {
                        HStack { Text("Загружаю и отправляю…").font(.caption); Spacer(); ProgressView() }
                    }
                    if !resultMsg.isEmpty && !lastOk {
                        Text(resultMsg).font(.caption).foregroundStyle(.red)
                    }
                    Button { send() } label: {
                        Text(sending ? "Отправка…" : "Отправить в выбранный чат")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(selectedId == nil || sending ? Color.secondary : Brand.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).disabled(selectedId == nil || sending)
                    Text("Файл прикрепляется к сообщению в выбранной сессии и остаётся в истории и на ai.cherfam.ru.").font(.caption2).foregroundStyle(.secondary)
                }
                Section("Сессии (\(filtered.count))") {
                    if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                    ForEach(filtered) { s in
                        Button {
                            selectedId = s.id
                        } label: {
                            HStack {
                                Image(systemName: selectedId == s.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedId == s.id ? Brand.accent : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.displayTitle).font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                                    Text(s.projectShortName).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Отправить генерацию")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Поиск по чатам")
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() }.disabled(sending) } }
            .task {
                loading = true
                sessions = (try? await app.api.sessions(archived: false)) ?? []
                loading = false
            }
        }
    }

    private func send() {
        guard let sid = selectedId, !sending else { return }
        sending = true
        resultMsg = ""
        Task {
            let (ok, msg) = await onSend(sid, text)
            sending = false
            lastOk = ok
            sentSid = ok ? sid : nil
            resultMsg = ok ? "Сообщение и файл доставлены в чат." : "Ошибка: \(msg)"
        }
    }
}

struct InlineGenCard: Identifiable {
    let id: String
    var prompt: String
    var status: String
    var detail: String
}

struct InlineGenCardRow: View {
    let card: InlineGenCard
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("AI-Студия · генерация прямо в чате").font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
                Spacer()
                if card.status == "running" { ProgressView().scaleEffect(0.7) }
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary) }.buttonStyle(.plain)
            }
            Text(card.prompt).font(.caption).foregroundStyle(.primary)
            Text(card.detail).font(.caption2).foregroundStyle(card.status == "error" ? Color.red : Color.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct SearchHitVM: Identifiable {
    var id: String { sessionId + "|" + String(time) + "|" + snippet.prefix(20) }
    let sessionId: String
    let sessionTitle: String
    let role: String
    let snippet: String
    let time: Double
}

extension APIClient {
    func globalSearch(query: String) async throws -> [SearchHitVM] {
        let d = try await request(path: "/search", method: "POST", body: ["query": query, "page_size": 40, "sort": "time_desc"], timeout: 45)
        return d.arr("items").map { h in
            SearchHitVM(sessionId: h.s("session_id"), sessionTitle: h.s("session_title"), role: h.s("role"),
                        snippet: h.s("snippet"), time: (h["time"] as? NSNumber)?.doubleValue ?? (h["time"] as? Double ?? 0))
        }
    }
}

struct GlobalSearchSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [SearchHitVM] = []
    @State private var searching = false
    @State private var searched = false
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    TextField("Поиск по сообщениям всех чатов…", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { run() }
                    Button("Найти") { run() }.disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                }
                .padding(12)
                List(hits) { h in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(h.sessionTitle.isEmpty ? "Сессия" : h.sessionTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(h.snippet).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                        HStack {
                            Text(h.role == "user" ? "Вы" : (h.role == "title" ? "Название" : "Ассистент")).font(.caption2).foregroundStyle(Brand.accent)
                            Spacer()
                            Button("Открыть чат") {
                                let sid = h.sessionId
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    app.requestedSessionID = sid
                                }
                            }.font(.caption.weight(.semibold))
                        }
                    }.padding(.vertical, 3)
                }
                if hits.isEmpty && !searching {
                    Text(errorText.isEmpty ? (searched ? "Ничего не найдено" : "Введите фразу для поиска по содержимому всех сессий") : errorText)
                        .font(.caption).foregroundStyle(.secondary).padding(20)
                    Spacer()
                }
            }
            .navigationTitle("Поиск по всем чатам")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
        }
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        errorText = ""
        Task {
            defer { searching = false; searched = true }
            do { hits = try await app.api.globalSearch(query: q) }
            catch { hits = []; errorText = "Ошибка поиска: \(error.localizedDescription)" }
        }
    }
}

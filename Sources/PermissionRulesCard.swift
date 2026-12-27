import SwiftUI

struct PermissionRulesCard: View {
    @EnvironmentObject var app: AppState
    @State private var globalMode = "auto"
    @State private var sessionMode = "auto"
    @State private var sessions: [SessionVM] = []
    @State private var selectedSession = ""
    @State private var statusMsg = ""
    @State private var isErr = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Правила разрешений (реальные рычаги ядра)").font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 6) {
                Text("Режим разрешений по умолчанию на сервере").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $globalMode) {
                    Text("Спрашивать (manual)").tag("manual")
                    Text("Авто (auto)").tag("auto")
                    Text("Не спрашивать (yolo)").tag("yolo")
                }.pickerStyle(.segmented)
                Button("Сохранить режим сервера") { Task { await saveGlobal() } }
                    .font(.caption.weight(.semibold)).disabled(busy)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Режим конкретной сессии").font(.caption).foregroundStyle(.secondary)
                if sessions.isEmpty {
                    Text("Сейчас нет активных сессий для выбора").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Picker("Сессия", selection: $selectedSession) {
                        ForEach(sessions) { s in
                            Text(s.displayTitle).tag(s.id)
                        }
                    }
                    Picker("", selection: $sessionMode) {
                        Text("Спрашивать").tag("manual")
                        Text("Авто").tag("auto")
                        Text("Никогда не спрашивать").tag("yolo")
                    }.pickerStyle(.segmented)
                    Button("Применить к выбранной сессии") { Task { await saveSessionMode() } }
                        .font(.caption.weight(.semibold)).disabled(busy || selectedSession.isEmpty)
                }
            }

            Divider()
            Text("Как работают правила в этой версии: кнопка «Разрешить для всей сессии» в карточке команды запоминает разрешение до конца текущей сессии. Свободные маски команд (например npm test:*) в REST API ядра 2.8.1 не опубликованы — поэтому здесь нет кнопок-имитаций. Режимы выше проверены записью в сервер.").font(.caption2).foregroundStyle(.secondary)

            if !statusMsg.isEmpty {
                Text(statusMsg).font(.caption).foregroundStyle(isErr ? Color.red : Brand.accent)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))
        .task {
            globalMode = (try? await app.api.globalPermissionMode()) ?? "auto"
            sessions = (try? await app.api.sessions(archived: false)) ?? []
            if selectedSession.isEmpty { selectedSession = sessions.first?.id ?? "" }
        }
    }

    private func saveGlobal() async {
        busy = true; defer { busy = false }
        do {
            try await app.api.setGlobalPermissionMode(globalMode)
            isErr = false; statusMsg = "Режим сервера сохранён: \(globalMode)"
        } catch { isErr = true; statusMsg = "Ошибка сохранения: \(error.localizedDescription)" }
    }

    private func saveSessionMode() async {
        busy = true; defer { busy = false }
        do {
            try await app.api.setSessionPermissionMode(sessionId: selectedSession, mode: sessionMode)
            isErr = false; statusMsg = "Режим «\(sessionMode)» применён к выбранной сессии"
        } catch { isErr = true; statusMsg = "Ошибка применения к сессии: \(error.localizedDescription)" }
    }
}

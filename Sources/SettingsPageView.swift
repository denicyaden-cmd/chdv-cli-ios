import SwiftUI
import UIKit

struct SettingsTabView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        WebSettingsHubView()
            .environmentObject(app)
    }
}

struct SettingsPageView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var serverURL = ""
    @State private var confirmLogout = false
    @State private var diagCopied = false
    @State private var showDiagPreview = false
    var showsClose = false

    var body: some View {
        Form {
            Section(header: Text("Язык / Language")) {
                Picker(tr("Язык интерфейса", "Interface language"), selection: $app.language) {
                    Text("Русский").tag("ru")
                    Text("English").tag("en")
                }
            }

            Section(header: Text(tr("Подключение к серверу", "Server connection"))) {
                TextField("https://ai.cherfam.ru", text: $serverURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button(tr("Сохранить адрес сервера", "Save server address")) {
                    let t = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty {
                        app.api.baseURLString = t
                        DiagLog.add("сохранён новый адрес сервера")
                    }
                }
                Button {
                    Task { await app.checkConnection() }
                } label: {
                    HStack {
                        Text(app.checkingConnection ? "Проверяю…" : tr("Проверить связь с сервером", "Check server connection"))
                        Spacer()
                        if app.checkingConnection { ProgressView().scaleEffect(0.8) }
                    }
                }
                .disabled(app.checkingConnection)
                if !app.connectionReport.isEmpty {
                    Text(app.connectionReport)
                        .font(.caption)
                        .foregroundStyle(app.connectionOK ? Color.green : Color.red)
                }
            }

            Section(header: Text(tr("Рабочая папка для новых сессий", "Default folder for new sessions")), footer: Text("Новые сессии, созданные с телефона, открываются в этой папке на сервере.")) {
                if !app.workspaces.isEmpty {
                    Picker(tr("Из проектов сервера", "From server projects"), selection: $app.workspaceRoot) {
                        ForEach(app.workspaces) { w in
                            Text("\(w.name) (\(w.root))").tag(w.root)
                        }
                        if !app.workspaces.contains(where: { $0.root == app.workspaceRoot }) {
                            Text(app.workspaceRoot).tag(app.workspaceRoot)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .onChange(of: app.workspaceRoot) { _, _ in app.markWorkspacePicked() }
                }
                TextField(tr("Путь папки на сервере", "Folder path on server"), text: $app.workspaceRoot)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                Button(tr("Обновить список проектов", "Refresh projects list")) { app.loadWorkspaces() }
                    .font(.caption)
            }

            Section(header: Text(tr("Модель и агент по умолчанию", "Default model & agent")), footer: Text("Эти параметры передаются в каждое сообщение из приложения. В открытом чате их можно быстро поменять чипами над полем ввода.")) {
                Picker(tr("Модель", "Model"), selection: $app.selectedModel) {
                    Text(tr("По умолчанию (конфиг сервера)", "Default (server config)")).tag("")
                    ForEach(app.models) { m in
                        Text(m.display).tag(m.alias)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker(tr("Режим разрешений", "Permission mode"), selection: $app.permissionMode) {
                    Text(tr("Как в настройках сессии/сервера", "Use session/server setting")).tag("")
                    Text("Авто (auto) — рутина сама, риск спрашивает").tag("auto")
                    Text(tr("Спрашивать разрешение (manual)", "Ask permission (manual)")).tag("manual")
                    Text(tr("Не спрашивать (yolo)", "Do not ask (yolo)")).tag("yolo")
                }

                Toggle(tr("Режим плана (plan mode)", "Plan mode"), isOn: $app.planMode)

                NavigationLink {
                    ModelContextSettingsView().environmentObject(app)
                } label: {
                    Label(tr("Контекст моделей (max_context)", "Model context (max_context)"), systemImage: "text.alignleft")
                }

                Picker(tr("Размышления", "Thinking"), selection: $app.thinkingLevel) {
                    Text(tr("Как настроено у модели", "Model default")).tag("")
                    Text(tr("Низкие (low)", "Low")).tag("low")
                    Text(tr("Средние (medium)", "Medium")).tag("medium")
                    Text(tr("Высокие (high)", "High")).tag("high")
                }
            }

            Section(header: Text(tr("Безопасность и Face ID", "Security & Face ID"))) {
                Toggle(tr("Face ID при открытии приложения", "Face ID on app launch"), isOn: $app.faceIDEnabled)
                if BiometricAuth.available() {
                    Picker(tr("Блокировать при сворачивании", "Lock when backgrounded"), selection: $app.lockDelaySeconds) {
                        Text(tr("Сразу", "Immediately")).tag(0)
                        Text(tr("Через 1 минуту", "After 1 minute")).tag(60)
                        Text(tr("Через 5 минут", "After 5 minutes")).tag(300)
                    }
                } else {
                    Text("Биометрия на устройстве недоступна").font(.caption).foregroundStyle(.secondary)
                }
                Button(tr("Изменить пароль / перезайти", "Change password / sign in again")) {
                    app.signOut()
                }
                Button(tr("Выйти из аккаунта", "Sign out"), role: .destructive) {
                    confirmLogout = true
                }
            }

            Section(header: Text(tr("Уведомления", "Notifications")), footer: Text("Уведомления в MAX приходят через бота «Мой Сервер» и работают даже при полностью закрытом приложении — но только по сессиям, которые использовались с этого телефона.")) {
                Toggle(tr("Локальные уведомления на iPhone", "Local notifications on iPhone"), isOn: $app.localNotifyEnabled)
                Toggle(tr("Дублировать в MAX (сессии с телефона)", "Also send to MAX (phone sessions)"), isOn: $app.maxNotifyEnabled)
            }

            Section(header: Text(tr("Внешний вид", "Appearance"))) {
                Picker(tr("Тема", "Theme"), selection: $app.themeMode) {
                    Text(tr("Тёмная", "Dark")).tag("dark")
                    Text(tr("Светлая", "Light")).tag("light")
                    Text(tr("Системная", "System")).tag("system")
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("Размер шрифта в чате", "Chat font size"))
                        Spacer()
                        Text("\(Int(app.fontScale * 100))%").foregroundStyle(.secondary)
                    }
                    Slider(value: $app.fontScale, in: 0.8...1.5, step: 0.05)
                }
                HStack(spacing: 10) {
                    ForEach([0.85, 1.0, 1.15, 1.3], id: \.self) { v in
                        Button("\(Int(v * 100))%") { app.fontScale = v }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .tint(abs(app.fontScale - v) < 0.01 ? Brand.mint : Color.gray)
                    }
                }
            }

            Section(header: Text(tr("Диагностика и журнал", "Diagnostics & logs"))) {
                Button {
                    UIPasteboard.general.string = DiagLog.text()
                    diagCopied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        diagCopied = false
                    }
                } label: {
                    Label(diagCopied ? "Скопировано!" : "Скопировать журнал диагностики", systemImage: diagCopied ? "checkmark" : "doc.on.doc")
                }
                DisclosureGroup(tr("Показать последние события", "Show recent events"), isExpanded: $showDiagPreview) {
                    let lines = Array(DiagLog.all().suffix(12).reversed())
                    if lines.isEmpty {
                        Text("Записей пока нет").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }
                Button(tr("Очистить журнал", "Clear log"), role: .destructive) { DiagLog.clear() }
            }

            Section(header: Text("Быстрый вызов из Shortcuts и системного буфера"), footer: Text("Отправка из других приложений: скопируйте текст или фото и нажмите «Из буфера» в чате, либо создайте в приложении «Команды» (Shortcuts) действие «Открыть URL» с адресом chdvcli://new?text=ВАШ_ТЕКСТ&auto=1 — приложение создаст сессию и сразу отправит запрос. Формат для существующей сессии: chdvcli://session/ID_СЕССИИ?text=...&auto=1. Отдельное расширение Share Extension не ставится, потому что оно потребовало бы четвёртый App ID, а бесплатный Apple ID разрешает только три (уже заняты Облаком, Дашбордом и CHDV CLI).")) {
                Button("Скопировать пример URL для Shortcuts") {
                    UIPasteboard.general.string = "chdvcli://new?text=" + "Привет%20из%20Shortcuts" + "&auto=1"
                    DiagLog.add("скопирован пример URL-схемы chdvcli://")
                }
                Text("Фоновое обновление кэша сессий включено: iOS периодически даёт приложению короткое время в фоне для обновления списка и локального кэша.")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            Section(header: Text(tr("О приложении", "About"))) {
                HStack {
                    Text(tr("Версия", "Version"))
                    Spacer()
                    Text(DiagLog.appVersion).foregroundStyle(.secondary)
                }
                Link(destination: URL(string: "https://github.com/denicyaden-cmd/chdv-cli-ios")!) {
                    HStack {
                        Text(tr("Исходный код на GitHub", "Source code on GitHub"))
                        Spacer()
                        Image(systemName: "arrow.up.right.square").font(.caption)
                    }
                }
                Text("Разработчик: ChDV  •  © ChDV")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .navigationTitle(tr("Настройки", "Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .onAppear {
            serverURL = app.api.baseURLString
            if app.workspaces.isEmpty { app.loadWorkspaces() }
            if app.models.isEmpty { app.loadModels() }
        }
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout) {
            Button("Выйти", role: .destructive) { app.signOut() }
            Button("Отмена", role: .cancel) {}
        }
    }
}

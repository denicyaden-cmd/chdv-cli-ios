import SwiftUI
import UIKit

struct SettingsTabView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        NavigationStack {
            SettingsPageView()
                .environmentObject(app)
        }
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
            Section(header: Text("Подключение к ноутбуку")) {
                TextField("https://cli.cherfam.ru", text: $serverURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button("Сохранить адрес сервера") {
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
                        Text(app.checkingConnection ? "Проверяю…" : "Проверить связь с ноутбуком")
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

            Section(header: Text("Рабочая папка для новых сессий"), footer: Text("Новые сессии, созданные с телефона, открываются в этой папке на ноутбуке.")) {
                if !app.workspaces.isEmpty {
                    Picker("Из проектов ноутбука", selection: $app.workspaceRoot) {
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
                TextField("Путь папки на ноутбуке", text: $app.workspaceRoot)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption)
                Button("Обновить список проектов") { app.loadWorkspaces() }
                    .font(.caption)
            }

            Section(header: Text("Модель и агент по умолчанию"), footer: Text("Эти параметры передаются в каждое сообщение из приложения. В открытом чате их можно быстро поменять чипами над полем ввода.")) {
                Picker("Модель", selection: $app.selectedModel) {
                    Text("По умолчанию (конфиг сервера)").tag("")
                    ForEach(app.models) { m in
                        Text(m.display).tag(m.alias)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker("Режим разрешений", selection: $app.permissionMode) {
                    Text("Как в настройках сессии/сервера").tag("")
                    Text("Авто (auto) — рутина сама, риск спрашивает").tag("auto")
                    Text("Спрашивать разрешение (manual)").tag("manual")
                    Text("Не спрашивать (yolo)").tag("yolo")
                }

                Toggle("Режим плана (plan mode)", isOn: $app.planMode)

                Picker("Размышления", selection: $app.thinkingLevel) {
                    Text("Как настроено у модели").tag("")
                    Text("Низкие (low)").tag("low")
                    Text("Средние (medium)").tag("medium")
                    Text("Высокие (high)").tag("high")
                }
            }

            Section(header: Text("Безопасность и Face ID")) {
                Toggle("Face ID при открытии приложения", isOn: $app.faceIDEnabled)
                if BiometricAuth.available() {
                    Picker("Блокировать при сворачивании", selection: $app.lockDelaySeconds) {
                        Text("Сразу").tag(0)
                        Text("Через 1 минуту").tag(60)
                        Text("Через 5 минут").tag(300)
                    }
                } else {
                    Text("Биометрия на устройстве недоступна").font(.caption).foregroundStyle(.secondary)
                }
                Button("Изменить пароль / перезайти") {
                    app.signOut()
                }
                Button("Выйти из аккаунта", role: .destructive) {
                    confirmLogout = true
                }
            }

            Section(header: Text("Уведомления"), footer: Text("Уведомления в MAX приходят через бота «Мой Сервер» и работают даже при полностью закрытом приложении — но только по сессиям, которые использовались с этого телефона.")) {
                Toggle("Локальные уведомления на iPhone", isOn: $app.localNotifyEnabled)
                Toggle("Дублировать в MAX (сессии с телефона)", isOn: $app.maxNotifyEnabled)
            }

            Section(header: Text("Внешний вид")) {
                Picker("Тема", selection: $app.themeMode) {
                    Text("Тёмная").tag("dark")
                    Text("Светлая").tag("light")
                    Text("Системная").tag("system")
                }
                Picker("Размер шрифта в чате", selection: $app.fontSizeChoice) {
                    Text("Компактный").tag("small")
                    Text("Обычный").tag("medium")
                    Text("Крупный").tag("large")
                }
            }

            Section(header: Text("Диагностика и журнал")) {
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
                DisclosureGroup("Показать последние события", isExpanded: $showDiagPreview) {
                    let lines = Array(DiagLog.all().suffix(12).reversed())
                    if lines.isEmpty {
                        Text("Записей пока нет").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Очистить журнал", role: .destructive) { DiagLog.clear() }
            }

            Section(header: Text("О приложении")) {
                HStack {
                    Text("Версия")
                    Spacer()
                    Text(DiagLog.appVersion).foregroundStyle(.secondary)
                }
                Link(destination: URL(string: "https://github.com/denicyaden-cmd/chdv-cli-ios")!) {
                    HStack {
                        Text("Исходный код на GitHub")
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
        .navigationTitle("Настройки")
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

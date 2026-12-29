import SwiftUI
import UIKit

private func cleanTitle(_ s: String) -> String {
    if let r = s.range(of: "·") {
        let t = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { return t }
    }
    return s.components(separatedBy: "/").last ?? s
}

// MARK: - Server connection

struct ServerSettingsScreen: View {
    @EnvironmentObject var app: AppState
    @State private var serverURL = ""

    var body: some View {
        Form {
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
            Section(header: Text("Текущий адрес")) {
                Text(app.api.baseURLString).font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Сервер и подключение", "Server & connection"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { serverURL = app.api.baseURLString }
    }
}

// MARK: - Workspace

struct WorkspaceSettingsScreen: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Form {
            Section(header: Text(tr("Рабочая папка для новых сессий", "Default folder for new sessions")),
                    footer: Text("Новые сессии открываются сразу в этой папке на сервере — без выбора папки при создании.")) {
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
                TextField("/home/denya", text: $app.workspaceRoot)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline)
                Button(tr("Обновить список проектов", "Refresh projects list")) { app.loadWorkspaces() }
            }
        }
        .navigationTitle(tr("Рабочая папка", "Workspace"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if app.workspaces.isEmpty { app.loadWorkspaces() } }
    }
}

// MARK: - Language

struct LanguageSettingsScreen: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Form {
            Section {
                ForEach([("ru", "Русский"), ("en", "English")], id: \.0) { code, label in
                    Button {
                        app.language = code
                    } label: {
                        HStack {
                            Text(label).foregroundStyle(.primary)
                            Spacer()
                            if app.language == code { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Язык", "Language"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Appearance (fixed theme circles)

struct ThemeSwatch: View {
    let palette: ThemePalette
    let selected: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: palette.bg)).frame(width: 28, height: 28)
            Circle().fill(Color(hex: palette.accent)).frame(width: 12, height: 12)
        }
        .frame(width: 28, height: 28)
        .overlay(Circle().stroke(selected ? Brand.accent : Color.white.opacity(0.18), lineWidth: selected ? 2 : 1))
    }
}

struct AppearanceSettingsScreen: View {
    @EnvironmentObject var app: AppState

    private var modeLabel: String {
        switch app.themeMode {
        case "light": return tr("Светлая", "Light")
        case "system": return tr("Системная", "System")
        default: return tr("Тёмная", "Dark")
        }
    }

    var body: some View {
        Form {
            Section(header: Text(tr("Оформление", "Appearance"))) {
                Picker(tr("Тема", "Theme"), selection: $app.themeMode) {
                    Text(tr("Светлая", "Light")).tag("light")
                    Text(tr("Тёмная", "Dark")).tag("dark")
                    Text(tr("Системная", "System")).tag("system")
                }
            }
            Section(header: Text(tr("Цветовая тема приложения", "App theme"))) {
                ForEach(ThemePresets.all, id: \.id) { p in
                    Button { app.themePreset = p.id } label: {
                        HStack(spacing: 12) {
                            ThemeSwatch(palette: p, selected: app.themePreset == p.id)
                            Text(p.name).font(.subheadline).foregroundStyle(.primary)
                            Spacer()
                            if app.themePreset == p.id { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Внешний вид", "Appearance"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Bubble color

struct BubbleColorSettingsScreen: View {
    @AppStorage("chdv.bubbleHex") private var bubbleHex = ""
    @EnvironmentObject var app: AppState

    private func colorBindingForBubble() -> Binding<Color> {
        Binding(get: {
            Color(hex: ThemeManager.bubbleHex(preset: app.themePreset, override: bubbleHex))
        }, set: { newC in
            bubbleHex = UIColor(newC).toHexString()
        })
    }

    var body: some View {
        Form {
            Section(header: Text(tr("Цвет твоих пузырей в чате", "Your bubble color"))) {
                HStack(spacing: 10) {
                    ForEach(["00E9A5", "38BDF8", "4D6BFE", "D97757", "A78BFA", "F472B6", "2D2D32"], id: \.self) { hex in
                        Button { bubbleHex = hex } label: {
                            ZStack {
                                Circle().fill(Color(hex: hex)).frame(width: 28, height: 28)
                                if bubbleHex == hex {
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(ThemeManager.isLightHex(hex) ? Color.black : Color.white)
                                }
                            }
                            .frame(width: 32, height: 32)
                        }.buttonStyle(.plain)
                    }
                }
                ColorPicker("Выбрать любой свой цвет", selection: colorBindingForBubble())
                Button("Вернуть цвет пузыря по выбранной теме") { bubbleHex = "" }
            }
            Section { Text("Цвет текста внутри пузыря подбирается автоматически — читаемый на любом фоне.").font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle(tr("Цвет сообщений", "Bubble color"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Typography

struct TypographySettingsScreen: View {
    @EnvironmentObject var app: AppState
    @AppStorage("chdv.transcriptFont") private var transcriptFont = "default"
    @AppStorage("chdv.codeFont") private var codeFont = "mono"

    private var fontPreset: String {
        if app.fontScale < 0.92 { return "small" }
        if app.fontScale < 1.08 { return "normal" }
        if app.fontScale < 1.24 { return "large" }
        return "xl"
    }

    private var presetStyle: String {
        if transcriptFont == "serif" { return "claude" }
        if transcriptFont == "rounded" { return "deepseek" }
        if transcriptFont == "mono" { return "chdv" }
        return "web"
    }

    var body: some View {
        Form {
            Section(header: Text(tr("Размер шрифта", "Font size"))) {
                Picker("", selection: Binding(get: { fontPreset }, set: { p in
                    switch p {
                    case "small": app.fontScale = 0.85
                    case "large": app.fontScale = 1.15
                    case "xl": app.fontScale = 1.3
                    default: app.fontScale = 1.0
                    }
                })) {
                    Text(tr("Маленький", "Small")).tag("small")
                    Text(tr("Обычный", "Normal")).tag("normal")
                    Text(tr("Крупный", "Large")).tag("large")
                    Text(tr("Очень крупный", "XL")).tag("xl")
                }.pickerStyle(.segmented)
                HStack {
                    Slider(value: $app.fontScale, in: 0.8...1.5, step: 0.05)
                    Text("\(Int(app.fontScale * 100))%").font(.caption).foregroundStyle(.secondary).frame(width: 40)
                }
            }
            Section(header: Text("Готовые стили")) {
                ForEach([("web", "Веб", "default", "mono"), ("claude", "Claude Code (с засечками)", "serif", "menlo"),
                         ("deepseek", "DeepSeek (округлый)", "rounded", "menlo"), ("chdv", "ChDV (моноширинный)", "mono", "mono")], id: \.0) { id, label, tf, cf in
                    Button { transcriptFont = tf; codeFont = cf } label: {
                        HStack {
                            Text(label).foregroundStyle(.primary)
                            Spacer()
                            if presetStyle == id { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                        }
                    }
                }
            }
            Section(header: Text("Шрифты по отдельности")) {
                Picker("Шрифт текста", selection: $transcriptFont) {
                    Text(tr("Системный (Веб)", "System")).tag("default")
                    Text(tr("С засечками (Claude)", "Serif")).tag("serif")
                    Text(tr("Округлый (DeepSeek)", "Rounded")).tag("rounded")
                    Text(tr("Моноширинный (ChDV)", "Mono")).tag("mono")
                }
                Picker("Шрифт кода", selection: $codeFont) {
                    Text("SF Mono").tag("mono")
                    Text("Menlo").tag("menlo")
                    Text("Courier").tag("courier")
                }
            }
        }
        .navigationTitle(tr("Шрифт и размер", "Typography"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Agent defaults & permission rules

struct AgentDefaultsScreen: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Form {
            Section(header: Text("Модель и режимы")) {
                Picker("Модель", selection: $app.selectedModel) {
                    Text("Модель сервера по умолчанию").tag("")
                    ForEach(app.models) { m in
                        Text(cleanTitle(m.display)).tag(m.alias)
                    }
                }.pickerStyle(.navigationLink)
                Picker("Разрешения по умолчанию", selection: $app.permissionMode) {
                    Text("Как в настройках сессии/сервера").tag("")
                    Text("Спрашивать (manual)").tag("manual")
                    Text("Авто (auto)").tag("auto")
                    Text("Не спрашивать (yolo)").tag("yolo")
                }
                Picker("Глубина размышлений", selection: $app.thinkingLevel) {
                    Text("Как у модели").tag("")
                    Text("Низкая").tag("low")
                    Text("Средняя").tag("medium")
                    Text("Высокая").tag("high")
                }
                Toggle("Режим плана по умолчанию", isOn: $app.planMode)
            }
            Section { Text("Значения передаются в каждое сообщение из приложения. Для текущей сессии их можно поменять в меню чата.").font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("Модель и агент")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if app.models.isEmpty { app.loadModels() } }
    }
}

struct PermissionRulesScreen: View {
    var body: some View {
        ScrollView {
            PermissionRulesCard().padding(14)
        }
        .background(Color(UIColor.systemBackground))
        .navigationTitle("Правила разрешений")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Turn behavior

struct TurnBehaviorScreen: View {
    @AppStorage("chdv.sendWhileRunning") private var sendWhileRunning = "steer"
    @AppStorage("chdv.autoFold") private var autoFold = true
    @AppStorage("chdv.toolSummary") private var toolSummary = true
    @AppStorage("chdv.autoTitle") private var autoTitle = true

    var body: some View {
        Form {
            Section(header: Text("Ход агента")) {
                Picker("Отправка во время работы", selection: $sendWhileRunning) {
                    Text("Steer").tag("steer")
                    Text("В очередь (Queue)").tag("queue")
                }.pickerStyle(.segmented)
            }
            Section {
                Toggle("Авто-сворачивание работы", isOn: $autoFold)
                Toggle("Сводка вызовов во время ответа", isOn: $toolSummary)
                Toggle("Автоматически давать заголовки", isOn: $autoTitle)
            } footer: {
                Text("Сворачивает вызовы в итог после завершения хода, группирует инструменты и называет новые сессии.")
            }
        }
        .navigationTitle("Отправка и сообщения")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Notifications

struct NotificationsSettingsScreen: View {
    @EnvironmentObject var app: AppState
    @AppStorage("chdv.notifySound") private var notifySound = true
    @AppStorage("chdv.notifyDone") private var notifyDone = true
    @AppStorage("chdv.notifyDecision") private var notifyDecision = true

    var body: some View {
        Form {
            Section {
                Toggle("Системные уведомления на iPhone", isOn: $app.localNotifyEnabled)
                Toggle("Задача завершена (MAX)", isOn: $notifyDone)
                    .onChange(of: notifyDone) { _, _ in app.syncNotifyFlags() }
                Toggle("Нужно моё решение (MAX)", isOn: $notifyDecision)
                    .onChange(of: notifyDecision) { _, _ in app.syncNotifyFlags() }
                Toggle("Звук уведомлений", isOn: $notifySound)
                Toggle("Дублировать в MAX", isOn: $app.maxNotifyEnabled)
            } footer: {
                Text("Уведомления в MAX работают даже при закрытом приложении — по сессиям, которые использовались с этого телефона.")
            }
        }
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Security & Face ID

struct SecuritySettingsScreen: View {
    @EnvironmentObject var app: AppState
    @State private var confirmLogout = false

    var body: some View {
        Form {
            Section(header: Text("Биометрия")) {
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
            }
            Section(header: Text("Сессия входа")) {
                Button("Изменить пароль / перезайти") { app.signOut() }
                Button("Выйти из аккаунта", role: .destructive) { confirmLogout = true }
            }
        }
        .navigationTitle("Безопасность и вход")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout) {
            Button("Выйти", role: .destructive) { app.signOut() }
            Button("Отмена", role: .cancel) {}
        }
    }
}

// MARK: - Data / diagnostics

struct DiagnosticsSettingsScreen: View {
    @State private var diagCopied = false
    @State private var showDiagPreview = false

    var body: some View {
        Form {
            Section(header: Text("Журнал диагностики")) {
                Button {
                    UIPasteboard.general.string = DiagLog.text()
                    diagCopied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        diagCopied = false
                    }
                } label: {
                    Label(diagCopied ? "Скопировано!" : "Скопировать журнал", systemImage: diagCopied ? "checkmark" : "doc.on.doc")
                }
                DisclosureGroup("Показать последние события", isExpanded: $showDiagPreview) {
                    let lines = Array(DiagLog.all().suffix(12).reversed())
                    if lines.isEmpty {
                        Text("Записей пока нет").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Очистить журнал", role: .destructive) { DiagLog.clear() }
            }
            Section(header: Text("Быстрый вызов из Shortcuts")) {
                Button("Скопировать пример URL для Shortcuts") {
                    UIPasteboard.general.string = "chdvcli://new?text=Привет%20из%20Shortcuts&auto=1"
                    DiagLog.add("скопирован пример URL-схемы chdvcli://")
                }
                Text("Формат: chdvcli://new?text=ВАШ_ТЕКСТ&auto=1 или chdvcli://session/ID_СЕССИИ?text=...&auto=1. Фоновое обновление кэша сессий включено.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Диагностика и данные")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - About

struct AboutSettingsScreen: View {
    @EnvironmentObject var app: AppState
    @State private var serverVer = ""

    var body: some View {
        Form {
            Section("CHDV CLI") {
                HStack { Text("Версия приложения"); Spacer(); Text(DiagLog.appVersion).foregroundStyle(.secondary) }
                HStack { Text("Версия сервера"); Spacer(); Text(serverVer.isEmpty ? "…" : serverVer).foregroundStyle(.secondary) }
                HStack { Text("Сервер"); Spacer(); Text(app.api.baseURLString).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Section {
                Link(destination: URL(string: "https://github.com/denicyaden-cmd/chdv-cli-ios")!) {
                    HStack {
                        Text("Исходный код на GitHub").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section { Text("Разработчик: ChDV · © ChDV").font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("О программе")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let m = try? await app.api.meta() { serverVer = m.s("server_version", default: "2.8.1") }
        }
    }
}

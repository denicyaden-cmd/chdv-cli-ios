import SwiftUI

struct PluginVM: Identifiable {
    let id: String
    let name: String
    let version: String
    let desc: String
    let enabled: Bool
    let state: String
}

struct MarketEntryVM: Identifiable {
    let id: String
    let name: String
    let desc: String
    let version: String
    let source: String
    let installed: Bool
}

struct SSHHostVM: Identifiable {
    let id: String
    let name: String
    let host: String
    let status: String
    let error: String
}

extension APIClient {
    func hubPlugins() async throws -> [PluginVM] {
        let d = try await request(path: "/plugins", timeout: 30)
        return d.arr("plugins").map {
            PluginVM(id: $0.s("id"), name: $0.s("display_name", default: $0.s("id")), version: $0.s("version"),
                     desc: $0.s("short_description", default: $0.s("description")), enabled: $0.b("enabled"), state: $0.s("state"))
        }
    }

    func hubPluginAction(id: String, action: String) async throws {
        _ = try await request(path: "/plugins/\(encodedHub(id)):\(action)", method: "POST", body: [:], timeout: 60)
    }

    func hubInstallPlugin(body: [String: Any]) async throws {
        _ = try await request(path: "/plugins", method: "POST", body: body, timeout: 180)
    }

    func hubMarketplace() async throws -> [MarketEntryVM] {
        let d = try await request(path: "/plugins/marketplace", timeout: 30)
        return d.arr("entries").map {
            MarketEntryVM(id: $0.s("id"), name: $0.s("display_name"), desc: $0.s("short_description", default: $0.s("description")),
                          version: $0.s("version"), source: $0.s("source"), installed: ($0["installed"] as? [String: Any]) != nil)
        }
    }

    func hubHosts() async throws -> [SSHHostVM] {
        let d = try await request(path: "/hosts", timeout: 20)
        return d.arr("hosts").map {
            SSHHostVM(id: $0.s("id"), name: $0.s("name", default: $0.s("id")), host: $0.s("host"),
                      status: $0.s("status"), error: $0.s("connect_error"))
        }
    }

    func hubSaveHost(id: String, wire: [String: Any]) async throws {
        _ = try await request(path: "/hosts/\(encodedHub(id))", method: "PUT", body: wire, timeout: 60)
    }

    func hubDeleteHost(id: String) async throws {
        _ = try await request(path: "/hosts/\(encodedHub(id))", method: "DELETE", body: [:], timeout: 30)
    }

    func hubTestHost(wire: [String: Any]) async throws -> (Bool, String) {
        let d = try await request(path: "/hosts:test", method: "POST", body: wire, timeout: 90)
        return (d.b("connected"), d.s("connect_error"))
    }

    func hubConnectHost(id: String) async throws {
        _ = try await request(path: "/hosts:connect", method: "POST", body: ["id": id], timeout: 90)
    }

    func hubProviderTypes() async -> [String: String] {
        guard let d = try? await request(path: "/config", timeout: 20) else { return [:] }
        let provs = d.dict("providers")
        var out: [String: String] = [:]
        for (k, v) in provs {
            if let dict = v as? [String: Any] {
                out[k] = dict.s("type")
            }
        }
        return out
    }

    func hubAddProvider(id: String, baseURL: String, apiKey: String) async throws {
        _ = try await request(path: "/config", method: "POST", body: [
            "providers": [id: ["type": "openai", "base_url": baseURL, "api_key": apiKey]]
        ], timeout: 60)
    }

    private func encodedHub(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }
}

struct WebSettingsHubView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var showsClose = false

    private var languageLabel: String { app.language == "en" ? "English" : "Русский" }
    private var appearanceLabel: String {
        switch app.themeMode {
        case "light": return tr("Светлая", "Light")
        case "system": return tr("Системная", "System")
        default: return tr("Тёмная", "Dark")
        }
    }
    private var workspaceShort: String {
        let root = app.workspaceRoot.isEmpty ? "/home/denya" : app.workspaceRoot
        return URL(fileURLWithPath: root).lastPathComponent
    }

    @ViewBuilder
    private func row<Dest: View>(_ title: String, _ icon: String, value: String = "", @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.body).foregroundStyle(Brand.accent).frame(width: 24, alignment: .center)
                Text(title).font(.body).foregroundStyle(.primary).lineLimit(1)
                Spacer(minLength: 6)
                if !value.isEmpty {
                    Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(tr("Подключение", "Connection"))) {
                    row(tr("Сервер и подключение", "Server & connection"), "network") {
                        ServerSettingsScreen().environmentObject(app)
                    }
                    row(tr("Рабочая папка сессий", "Session folder"), "folder", value: workspaceShort) {
                        WorkspaceSettingsScreen().environmentObject(app)
                    }
                }

                Section(header: Text(tr("Приложение", "App"))) {
                    row(tr("Язык", "Language"), "globe", value: languageLabel) {
                        LanguageSettingsScreen().environmentObject(app)
                    }
                    row(tr("Внешний вид", "Appearance"), "moon", value: appearanceLabel) {
                        AppearanceSettingsScreen().environmentObject(app)
                    }
                    row(tr("Цвет сообщений", "Bubble color"), "paintpalette") {
                        BubbleColorSettingsScreen().environmentObject(app)
                    }
                    row(tr("Шрифт и размер текста", "Font & text size"), "textformat.size", value: "\(Int(app.fontScale * 100))%") {
                        TypographySettingsScreen().environmentObject(app)
                    }
                }

                Section(header: Text(tr("Работа агента", "Agent"))) {
                    row(tr("Модель и агент по умолчанию", "Default model & agent"), "sparkles") {
                        AgentDefaultsScreen().environmentObject(app)
                    }
                    row(tr("Контекст моделей", "Model context"), "text.alignleft", value: "max_context") {
                        ModelContextSettingsView().environmentObject(app)
                    }
                    row(tr("Отправка и сообщения", "Sending & messages"), "text.bubble") {
                        TurnBehaviorScreen()
                    }
                    row(tr("Правила разрешений", "Permission rules"), "checkmark.shield") {
                        PermissionRulesScreen()
                    }
                    row(tr("Провайдеры", "Providers"), "bolt", value: "\(app.models.count)") {
                        ProvidersHubTab().environmentObject(app)
                            .navigationTitle(tr("Провайдеры", "Providers"))
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }

                Section(header: Text(tr("Безопасность и связь", "Security & alerts"))) {
                    row(tr("Уведомления", "Notifications"), "bell") {
                        NotificationsSettingsScreen().environmentObject(app)
                    }
                    row(tr("Безопасность и вход", "Security & sign in"), "lock.shield") {
                        SecuritySettingsScreen().environmentObject(app)
                    }
                    row("SSH-хосты", "server.rack") {
                        SSHHubTab().environmentObject(app)
                            .navigationTitle("SSH-хосты")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }

                Section(header: Text(tr("Расширения и система", "Extensions & system"))) {
                    row(tr("Плагины", "Plugins"), "puzzlepiece.extension") {
                        PluginsHubTab().environmentObject(app)
                            .navigationTitle(tr("Плагины", "Plugins"))
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    row(tr("Диагностика и данные", "Diagnostics & data"), "doc.text.magnifyingglass") {
                        DiagnosticsSettingsScreen()
                    }
                    row(tr("О программе", "About"), "info.circle", value: DiagLog.appVersion) {
                        AboutSettingsScreen().environmentObject(app)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(tr("Настройки", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsClose {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark").font(.body) }
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct CardBox<Content: View>: View {
    let title: String?
    let content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct GeneralHubTab: View {
    @EnvironmentObject var app: AppState
    @AppStorage("chdv.sendWhileRunning") private var sendWhileRunning = "steer"
    @AppStorage("chdv.autoFold") private var autoFold = true
    @AppStorage("chdv.toolSummary") private var toolSummary = true
    @AppStorage("chdv.autoTitle") private var autoTitle = true
    @AppStorage("chdv.notifySound") private var notifySound = true
    @AppStorage("chdv.notifyDone") private var notifyDone = true
    @AppStorage("chdv.notifyDecision") private var notifyDecision = true
    @AppStorage("chdv.transcriptFont") private var transcriptFont = "default"
    @AppStorage("chdv.codeFont") private var codeFont = "mono"
    @State private var showClassic = false
    @AppStorage("chdv.bubbleHex") private var bubbleHex = ""

    private func colorBindingForBubble() -> Binding<Color> {
        Binding(get: {
            Color(hex: ThemeManager.bubbleHex(preset: app.themePreset, override: bubbleHex))
        }, set: { newC in
            bubbleHex = UIColor(newC).toHexString()
        })
    }

    private func fontPresetPill(_ label: String, _ tf: String, _ cf: String) -> some View {
        let active = transcriptFont == tf && codeFont == cf
        return Button {
            transcriptFont = tf; codeFont = cf
        } label: {
            Text(label).font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(active ? Brand.accent.opacity(0.22) : Color.secondary.opacity(0.10))
                .foregroundStyle(active ? Brand.accent : Color.primary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? Brand.accent.opacity(0.5) : Color.clear, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    private var fontPreset: String {
        if app.fontScale < 0.92 { return "small" }
        if app.fontScale < 1.08 { return "normal" }
        if app.fontScale < 1.24 { return "large" }
        return "xl"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardBox(tr("Цветовая тема приложения", "App theme")) {
                    ForEach(ThemePresets.all, id: \.id) { p in
                        Button { app.themePreset = p.id } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle().fill(Color(hex: p.bg)).frame(width: 26, height: 26).overlay(Circle().stroke(Color.white.opacity(0.2)))
                                    Circle().fill(Color(hex: p.accent)).frame(width: 12, height: 12).offset(x: 6, y: -6)
                                }
                                Text(p.name).font(.subheadline).foregroundStyle(.primary)
                                Spacer()
                                if app.themePreset == p.id { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                            }
                        }.buttonStyle(.plain)
                        if p.id != ThemePresets.all.last?.id { Divider() }
                    }
                }

                CardBox(tr("Цвет твоих пузырей в чате", "Your bubble color")) {
                    HStack(spacing: 12) {
                        ForEach(["00E9A5", "38BDF8", "4D6BFE", "D97757", "A78BFA", "F472B6", "2D2D32"], id: \.self) { hex in
                            Button { bubbleHex = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 28, height: 28)
                                    .overlay(Circle().stroke(bubbleHex == hex ? Color.white : Color.clear, lineWidth: 2))
                            }.buttonStyle(.plain)
                        }
                    }
                    ColorPicker("Выбрать любой свой цвет", selection: colorBindingForBubble())
                    Button("Вернуть цвет пузыря по выбранной теме") { bubbleHex = "" }.font(.caption)
                    Text("Цвет текста внутри пузыря подбирается автоматически — читаемый на любом фоне.").font(.caption2).foregroundStyle(.secondary)
                }

                CardBox(tr("Параметры приложения", "App preferences")) {
                    Text(tr("Оформление", "Appearance")).font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: $app.themeMode) {
                        Label(tr("Светлая", "Bright"), systemImage: "sun.max").tag("light")
                        Label(tr("Тёмная", "Dark"), systemImage: "moon").tag("dark")
                        Text(tr("Системная", "System")).tag("system")
                    }.pickerStyle(.segmented)

                    Text(tr("Язык", "Language")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Picker("", selection: $app.language) {
                        Text("Русский").tag("ru")
                        Text("English").tag("en")
                    }.pickerStyle(.segmented)

                    Text(tr("Размер шрифта", "Font size")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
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
                        Text("\(Int(app.fontScale * 100))%").font(.caption2).foregroundStyle(.secondary).frame(width: 36)
                    }
                }

                CardBox(tr("Шрифты", "Typefaces and fonts")) {
                    HStack(spacing: 6) {
                        fontPresetPill("Веб", "default", "mono")
                        fontPresetPill("Claude Code", "serif", "menlo")
                        fontPresetPill("DeepSeek", "rounded", "menlo")
                        fontPresetPill("ChDV", "mono", "mono")
                    }
                    Text("Готовые стили: Веб — классический системный; Claude Code — с засечками; DeepSeek — округлый; ChDV — технический моноширинный.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Divider()
                    HStack {
                        Text("Шрифт текста").font(.subheadline)
                        Spacer()
                        Picker("", selection: $transcriptFont) {
                            Text(tr("Системный (Веб)", "System")).tag("default")
                            Text(tr("С засечками (Claude)", "Serif")).tag("serif")
                            Text(tr("Округлый (DeepSeek)", "Rounded")).tag("rounded")
                            Text(tr("Моноширинный (ChDV)", "Mono")).tag("mono")
                        }.labelsHidden()
                    }
                    Divider()
                    HStack {
                        Text("Шрифт кода").font(.subheadline)
                        Spacer()
                        Picker("", selection: $codeFont) {
                            Text("SF Mono").tag("mono")
                            Text("Menlo").tag("menlo")
                            Text("Courier").tag("courier")
                        }.labelsHidden()
                    }
                }

                CardBox(tr("Ход агента и сообщения", "Turn behavior")) {
                    Text(tr("Отправка во время работы (действие большой кнопки)", "Send while running (main send button)")).font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: $sendWhileRunning) {
                        Text("Steer").tag("steer")
                        Text(tr("В очередь (Queue)", "Queue")).tag("queue")
                    }.pickerStyle(.segmented)

                    Toggle(isOn: $autoFold) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Авто-сворачивание работы", "Auto-fold messages")).font(.subheadline)
                            Text(tr("Когда ход завершается, вызовы складываются в одну строку-итог", "When turn ends, tool work folds into a summary line")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    Toggle(isOn: $toolSummary) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Сводка вызовов во время ответа", "Tool call summary")).font(.subheadline)
                            Text(tr("Группировать подряд идущие вызовы инструментов", "Group consecutive tool calls into summary")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    Toggle(isOn: $autoTitle) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Автоматически давать заголовки", "Auto-generate title")).font(.subheadline)
                            Text(tr("Название новой сессии после первого ответа", "Name new sessions after first reply")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }

                CardBox(tr("Уведомления", "Notifications")) {
                    Toggle(tr("Системные уведомления на iPhone", "System notifications"), isOn: $app.localNotifyEnabled)
                    Divider()
                    Toggle("Задача завершена (MAX)", isOn: $notifyDone)
                        .onChange(of: notifyDone) { _, _ in app.syncNotifyFlags() }
                    Toggle("Нужно моё решение (MAX)", isOn: $notifyDecision)
                        .onChange(of: notifyDecision) { _, _ in app.syncNotifyFlags() }
                    Divider()
                    Toggle(tr("Звук уведомлений", "Notification sound"), isOn: $notifySound)
                    Divider()
                    Toggle(tr("Дублировать в MAX", "Send to MAX"), isOn: $app.maxNotifyEnabled)
                }

                CardBox(tr("Подключение и безопасность", "Connection & security")) {
                    Button { showClassic = true } label: {
                        HStack {
                            Label(tr("Адрес сервера, Face ID и журнал диагностики", "Server URL, Face ID & logs"), systemImage: "lock.shield").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .sheet(isPresented: $showClassic) {
            NavigationStack { SettingsPageView(showsClose: true).environmentObject(app) }
        }
    }
}

struct AgentHubTab: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                CardBox(tr("Модель и агент по умолчанию", "Agent defaults")) {
                    Text(tr("Модель по умолчанию (новые сессии с телефона)", "Default model for phone sessions")).font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: $app.selectedModel) {
                        Text(tr("Модель сервера по умолчанию", "Server default")).tag("")
                        ForEach(app.models) { m in
                            Text(cleanModelTitle(m.display)).tag(m.alias)
                        }
                    }
                    .pickerStyle(.navigationLink)

                    Text(tr("Разрешения по умолчанию", "Default permission")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Picker("", selection: $app.permissionMode) {
                        Text(tr("Спрашивать", "Ask")).tag("manual")
                        Text(tr("Авто", "Ask needed")).tag("auto")
                        Text(tr("Не спрашивать", "Never")).tag("yolo")
                    }.pickerStyle(.segmented)

                    Text(tr("Глубина размышлений", "Thinking by default")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Picker("", selection: $app.thinkingLevel) {
                        Text(tr("Как у модели", "Default")).tag("")
                        Text(tr("Низкая", "Low")).tag("low")
                        Text(tr("Средняя", "Medium")).tag("medium")
                        Text(tr("Высокая", "High")).tag("high")
                    }.pickerStyle(.segmented)

                    Toggle(tr("Режим плана по умолчанию", "Plan mode by default"), isOn: $app.planMode)
                    Text(tr("Значения передаются в каждое сообщение из приложения. Для текущей сессии их можно быстро поменять в меню чата.", "Sent with every message from this app.")).font(.caption2).foregroundStyle(.secondary)
                }

                CardBox(tr("Рабочая папка новых сессий", "Workspace for new sessions")) {
                    Picker(tr("Проект", "Project"), selection: $app.workspaceRoot) {
                        ForEach(app.workspaces) { w in
                            Text("\(w.name) (\(w.root))").tag(w.root)
                        }
                        Text("/home/denya").tag("/home/denya")
                    }
                    TextField("/home/denya", text: $app.workspaceRoot).font(.caption)
                    Button(tr("Обновить список проектов", "Refresh workspaces")) { app.loadWorkspaces() }.font(.caption)
                }
                PermissionRulesCard().environmentObject(app)
            }
            .padding(14)
        }
    }

    private func cleanModelTitle(_ s: String) -> String {
        if let r = s.range(of: "·") {
            let t = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return t }
        }
        return s
    }
}

struct ProvidersHubTab: View {
    @EnvironmentObject var app: AppState
    @State private var types: [String: String] = [:]
    @State private var search = ""
    @State private var showAdd = false
    @State private var refreshingModels = false

    private var grouped: [(key: String, items: [ModelOption])] {
        var dict: [String: [ModelOption]] = [:]
        for m in app.models {
            let p = m.provider.isEmpty ? "Провайдер" : m.provider
            if p.hasPrefix("managed:") { continue }
            dict[p, default: []].append(m)
        }
        return dict.keys.sorted().compactMap { k in
            let items = dict[k] ?? []
            if !search.isEmpty, !k.lowercased().contains(search.lowercased()), !items.contains(where: { $0.display.lowercased().contains(search.lowercased()) }) {
                return nil
            }
            return (key: k, items: items)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text(tr("Провайдеры моделей", "Model providers")).font(.headline)
                    Spacer()
                    Button { showAdd = true } label: {
                        Label(tr("Добавить", "Add"), systemImage: "plus").font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
                TextField(tr("Поиск провайдера или модели", "Search"), text: $search)
                    .padding(8).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 8))
                    .font(.caption)
                Button { Task { await refreshModels() } } label: {
                    HStack(spacing: 8) {
                        if refreshingModels { ProgressView().scaleEffect(0.75) } else { Image(systemName: "arrow.clockwise") }
                        Text(refreshingModels ? "Обновляю модели…" : tr("Обновить модели", "Refresh models"))
                        Spacer()
                        Text("\(app.models.count)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .font(.subheadline).padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.secondary.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain).disabled(refreshingModels)
            }
            .padding(.horizontal, 14).padding(.top, 12)

            List(grouped, id: \.key) { group in
                Section {
                    NavigationLink {
                        ProviderModelsList(provider: group.key, models: group.items)
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.16)).frame(width: 36, height: 36)
                                .overlay(Text(String(group.key.prefix(1)).uppercased()).font(.headline))
                            Text(group.key).font(.subheadline.weight(.semibold))
                            Text(types[group.key] ?? "API")
                                .font(.caption2).padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14)).clipShape(Capsule())
                            Spacer()
                            Text("\(group.items.count) мод.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .task {
            if app.models.isEmpty { app.loadModels() }
            types = await app.api.hubProviderTypes()
        }
        .sheet(isPresented: $showAdd) {
            AddProviderSheet { app.loadModels(); Task { types = await app.api.hubProviderTypes() } }.environmentObject(app)
        }
    }

    private func refreshModels() async {
        refreshingModels = true
        defer { refreshingModels = false }
        await app.refreshModelsAsync()
        types = await app.api.hubProviderTypes()
    }
}

struct ProviderModelsList: View {
    @EnvironmentObject var app: AppState
    let provider: String
    let models: [ModelOption]
    @State private var q = ""

    var body: some View {
        List(models.filter { q.isEmpty || $0.display.lowercased().contains(q.lowercased()) || $0.alias.lowercased().contains(q.lowercased()) }) { m in
            Button {
                app.selectedModel = m.alias
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.display).font(.subheadline).foregroundStyle(.primary)
                        Text(m.alias).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if app.selectedModel == m.alias { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                }
            }
        }
        .searchable(text: $q)
        .navigationTitle(provider)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AddProviderSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void
    @State private var id = ""
    @State private var url = ""
    @State private var key = ""
    @State private var busy = false
    @State private var err = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Провайдер OpenAI-совместимого API"), footer: Text("Запись добавляется в секцию providers конфига на сервере через API слияния. Ключ нигде не выводится и не сохраняется в логах приложения.")) {
                    TextField("ID провайдера (например, myapi)", text: $id).autocorrectionDisabled().textInputAutocapitalization(.never)
                    TextField("Base URL (https://.../v1)", text: $url).keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                    SecureField("API-ключ", text: $key)
                }
                if !err.isEmpty { Text(err).font(.caption).foregroundStyle(.red) }
            }
            .navigationTitle("Новый провайдер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        Task { await save() }
                    }.disabled(busy || id.trimmingCharacters(in: .whitespaces).isEmpty || url.isEmpty)
                }
            }
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            try await app.api.hubAddProvider(id: id.trimmingCharacters(in: .whitespaces), baseURL: url.trimmingCharacters(in: .whitespaces), apiKey: key)
            DiagLog.add("добавлен провайдер моделей: \(id)")
            onSaved()
            dismiss()
        } catch {
            err = error.localizedDescription
        }
    }
}

struct SSHHubTab: View {
    @EnvironmentObject var app: AppState
    @State private var hosts: [SSHHostVM] = []
    @State private var loading = false
    @State private var showAdd = false
    @State private var err = ""
    @State private var busyId: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Text("SSH hosts").font(.headline)
                    Spacer()
                    Button { showAdd = true } label: {
                        Label("Добавить хост", systemImage: "plus").font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.14)).clipShape(RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }

                if loading { ProgressView().frame(maxWidth: .infinity).padding() }
                if !err.isEmpty { Text(err).font(.caption).foregroundStyle(.red) }

                if hosts.isEmpty && !loading {
                    VStack(spacing: 8) {
                        Text("SSH-хостов пока нет").font(.subheadline.weight(.medium))
                        Text("Подключите удалённый сервер по SSH, чтобы запускать на нём сессии с этого телефона.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(20).frame(maxWidth: .infinity)
                    .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    ForEach(hosts) { h in
                        CardBox {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(h.name).font(.subheadline.weight(.semibold))
                                    Text(h.host).font(.caption).foregroundStyle(.secondary)
                                    HStack(spacing: 6) {
                                        Circle().fill(h.status == "ready" ? Color.green : (h.status == "connecting" ? Color.orange : Color.gray)).frame(width: 7, height: 7)
                                        Text(h.status == "ready" ? "Подключён" : h.status).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if busyId == h.id { ProgressView().scaleEffect(0.8) }
                                Button("Подключить") { Task { await connect(h.id) } }.font(.caption).disabled(busyId != nil)
                            }
                            if !h.error.isEmpty { Text(h.error).font(.caption2).foregroundStyle(.red).lineLimit(3) }
                            HStack {
                                Spacer()
                                Button("Удалить", role: .destructive) { Task { try? await app.api.hubDeleteHost(id: h.id); await load() } }.font(.caption2)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showAdd) { AddSSHHostSheet { await load() }.environmentObject(app) }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { hosts = try await app.api.hubHosts() } catch { err = error.localizedDescription }
    }

    private func connect(_ id: String) async {
        busyId = id
        defer { busyId = nil }
        try? await app.api.hubConnectHost(id: id)
        await load()
    }
}

struct AddSSHHostSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var onDone: () async -> Void
    @State private var name = ""
    @State private var target = ""
    @State private var identity = ""
    @State private var testMsg = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("SSH-подключение"), footer: Text("В поле SSH-адреса укажите user@host (ключ из ~/.ssh сервера или путь к файлу ключа ниже). Для нестандартного порта используйте запись в ~/.ssh/config на сервере.")) {
                    TextField("Имя хоста (например, server)", text: $name)
                    TextField("SSH-адрес (user@192.168.1.10)", text: $target).autocorrectionDisabled().textInputAutocapitalization(.never)
                    TextField("Путь к приватному ключу (необязательно)", text: $identity).autocorrectionDisabled().textInputAutocapitalization(.never).font(.caption)
                }
                if !testMsg.isEmpty { Text(testMsg).font(.caption).foregroundStyle(testMsg.contains("OK") ? Brand.mint : Color.red) }
                Button("Проверить соединение") { Task { await testConn() } }.disabled(busy || target.isEmpty)
            }
            .navigationTitle("Новый SSH-хост")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") { Task { await save() } }.disabled(busy || target.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var idString: String {
        let base = (name.isEmpty ? target : name).lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        return base.isEmpty ? "host" : String(base.prefix(40))
    }

    private func wire() -> [String: Any] {
        var d: [String: Any] = ["host": target.trimmingCharacters(in: .whitespaces), "name": name.isEmpty ? idString : name, "enabled": true]
        if !identity.trimmingCharacters(in: .whitespaces).isEmpty { d["identity_file"] = identity.trimmingCharacters(in: .whitespaces) }
        return d
    }

    private func testConn() async {
        busy = true; defer { busy = false }
        let r = (try? await app.api.hubTestHost(wire: wire())) ?? (false, "Сервер не ответил")
        testMsg = r.0 ? "Проверка соединения: OK" : "Ошибка подключения: \(r.1)"
    }

    private func save() async {
        busy = true; defer { busy = false }
        do {
            try await app.api.hubSaveHost(id: idString, wire: wire())
            await onDone()
            dismiss()
        } catch { testMsg = "Ошибка сохранения: \(error.localizedDescription)" }
    }
}

struct PluginsHubTab: View {
    @EnvironmentObject var app: AppState
    @State private var segment = 0
    @State private var plugins: [PluginVM] = []
    @State private var market: [MarketEntryVM] = []
    @State private var marketErr = ""
    @State private var loading = false
    @State private var search = ""
    @State private var showInstall = false

    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $segment) {
                Text(tr("Маркетплейс", "Marketplace")).tag(0)
                Text(tr("Мои плагины", "My plugins")).tag(1)
            }.pickerStyle(.segmented).padding(.horizontal, 14).padding(.top, 10)
            .onChange(of: segment) { _, s in Task { if s == 0 && market.isEmpty { await loadMarket() } else if s == 1 { await loadPlugins() } } }

            HStack {
                TextField(tr("Поиск плагинов", "Search plugins"), text: $search)
                    .padding(8).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 8)).font(.caption)
                Button { showInstall = true } label: {
                    Image(systemName: "plus").padding(8).background(Color.secondary.opacity(0.14)).clipShape(Circle())
                }.buttonStyle(.plain)
            }.padding(.horizontal, 14)

            if loading { ProgressView() }
            if segment == 0 {
                if !marketErr.isEmpty {
                    VStack(spacing: 10) {
                        HStack {
                            Text(marketErr).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Повторить") { Task { await loadMarket() } }.font(.caption)
                        }
                        Text("Управлять уже установленными плагинами можно во вкладке «Мои плагины» — или установить по источнику через кнопку + выше.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(12).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 14)
                }
                List(marketFiltered) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(e.name).font(.subheadline.weight(.medium))
                                if !e.version.isEmpty { Text(e.version).font(.caption2).foregroundStyle(.secondary) }
                            }
                            Text(e.desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        if e.installed { Text("Установлен").font(.caption2).foregroundStyle(Brand.mint) }
                        else {
                            Button("Установить") { Task { try? await app.api.hubInstallPlugin(body: !e.source.isEmpty ? ["source": e.source] : ["marketplace_id": e.id]); await loadMarket() } }.font(.caption)
                        }
                    }
                }.listStyle(.plain)
            } else {
                List {
                    Button { segment = 1; Task { await loadPlugins() } } label: { Label("Обновить список", systemImage: "arrow.clockwise").font(.caption) }
                    ForEach(pluginsFiltered) { p in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.15)).frame(width: 36, height: 36)
                                .overlay(Image(systemName: "sparkles").font(.caption).foregroundStyle(Brand.cyan))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(p.name).font(.subheadline.weight(.medium))
                                    if !p.version.isEmpty { Text(p.version).font(.caption2).foregroundStyle(.secondary) }
                                }
                                if !p.desc.isEmpty { Text(p.desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
                                if p.state == "error" { Text("Ошибка загрузки плагина").font(.caption2).foregroundStyle(.red) }
                            }
                            Spacer()
                            Toggle("", isOn: Binding(get: { p.enabled }, set: { on in
                                Task {
                                    try? await app.api.hubPluginAction(id: p.id, action: on ? "enable" : "disable")
                                    await loadPlugins()
                                }
                            })).labelsHidden().tint(Brand.accent)
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                Task { try? await app.api.hubPluginAction(id: p.id, action: "remove"); await loadPlugins() }
                            } label: { Label("Удалить плагин", systemImage: "trash") }
                        }
                    }
                    if plugins.isEmpty && !loading {
                        Text("Установленных плагинов пока нет — нажмите + выше, чтобы установить плагин по источнику.").font(.caption).foregroundStyle(.secondary)
                    }
                }.listStyle(.plain)
            }
        }
        .task { await loadPlugins() }
        .sheet(isPresented: $showInstall) { InstallPluginSheet(onDone: { Task { await loadPlugins() } }).environmentObject(app) }
    }

    private var pluginsFiltered: [PluginVM] { search.isEmpty ? plugins : plugins.filter { $0.name.lowercased().contains(search.lowercased()) || $0.desc.lowercased().contains(search.lowercased()) } }
    private var marketFiltered: [MarketEntryVM] { search.isEmpty ? market : market.filter { $0.name.lowercased().contains(search.lowercased()) || $0.desc.lowercased().contains(search.lowercased()) } }

    private func loadPlugins() async {
        loading = true; defer { loading = false }
        plugins = (try? await app.api.hubPlugins()) ?? []
    }
    private func loadMarket() async {
        loading = true; defer { loading = false }
        do { market = try await app.api.hubMarketplace(); marketErr = "" }
        catch { marketErr = "Каталог маркетплейса сейчас недоступен на сервере." }
    }
}

struct InstallPluginSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void
    @State private var source = ""
    @State private var err = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Установка по источнику"), footer: Text("Git-ссылка или путь к папке/архиву плагина на домашнем сервере. Установка выполняется движком сервера.")) {
                    TextField("git@github.com:... или /путь/к/плагину", text: $source).autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                if !err.isEmpty { Text(err).font(.caption).foregroundStyle(.red) }
            }
            .navigationTitle("Установить плагин")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Установить") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await app.api.hubInstallPlugin(body: ["source": source.trimmingCharacters(in: .whitespaces)]); onDone(); dismiss() }
                            catch { err = error.localizedDescription }
                        }
                    }.disabled(busy || source.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct AboutHubTab: View {
    @EnvironmentObject var app: AppState
    @State private var serverVer = ""
    var body: some View {
        List {
            Section("CHDV CLI") {
                HStack { Text("Версия приложения"); Spacer(); Text(DiagLog.appVersion).foregroundStyle(.secondary) }
                HStack { Text("Версия сервера"); Spacer(); Text(serverVer.isEmpty ? "…" : serverVer).foregroundStyle(.secondary) }
                HStack { Text("Сервер"); Spacer(); Text(app.api.baseURLString).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Section { Text("Разработчик: ChDV · © ChDV").font(.caption).foregroundStyle(.secondary) }
        }
        .task {
            if let m = try? await app.api.meta() { serverVer = m.s("server_version", default: "2.8.1") }
        }
    }
}

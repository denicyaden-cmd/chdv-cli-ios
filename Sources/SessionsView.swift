import SwiftUI

@MainActor
final class SessionsStore: ObservableObject {
    @Published var items: [SessionVM] = []
    @Published var loading = false
    @Published var errorText: String?

    let api: APIClient
    init(api: APIClient) { self.api = api }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            items = try await api.sessions()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    func createAndOpen(completion: @escaping (String) -> Void) {
        Task { [weak self] in
            guard let self else { return }
            self.loading = true
            defer { self.loading = false }
            do {
                let root = self.items.first?.workspaceRoot ?? "/home/den-nout"
                let sid = try await self.api.createSession(workspaceRoot: root)
                self.items = try await self.api.sessions()
                completion(sid)
            } catch {
                self.errorText = error.localizedDescription
            }
        }
    }

    func archive(_ item: SessionVM) {
        items.removeAll { $0.id == item.id }
        Task { [weak self] in
            guard let self else { return }
            do { try await self.api.archiveSessions(ids: [item.id]) }
            catch { await self.refresh() }
        }
    }
}

struct SessionRowView: View {
    let item: SessionVM

    private var dotColor: Color {
        if item.pendingInteraction != "none" && !item.pendingInteraction.isEmpty { return Color.orange }
        if item.activity == "running" { return Brand.cyan }
        return Brand.accent
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(dotColor).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if !item.lastPrompt.isEmpty {
                    Text(item.lastPrompt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text(TimeText.fromISO(item.updatedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if item.pendingInteraction != "none" && !item.pendingInteraction.isEmpty {
                    Text("Ждёт ответа")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct SessionsView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var store: SessionsStore
    @State private var path = NavigationPath()
    @State private var showSettings = false

    init(api: APIClient) {
        _store = StateObject(wrappedValue: SessionsStore(api: api))
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.items.isEmpty && !store.loading {
                    VStack(spacing: 14) {
                        Image("BrandLogo").resizable().scaledToFit().frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 18))
                        Text(store.errorText ?? "Сессий пока нет")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            store.createAndOpen { sid in path.append(sid) }
                        } label: {
                            Text("Создать сессию")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 20).padding(.vertical, 10)
                                .background(Brand.mint).foregroundStyle(Brand.ink)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(24)
                } else {
                    List {
                        if let err = store.errorText, !err.isEmpty {
                            Text(err).font(.caption).foregroundStyle(.red)
                        }
                        ForEach(store.items) { item in
                            NavigationLink(value: item.id) {
                                SessionRowView(item: item)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button { store.archive(item) } label: {
                                    Label("В архив", systemImage: "archivebox")
                                }
                                .tint(.indigo)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await store.refresh() }
                }
            }
            .navigationTitle("CHDV CLI")
            .navigationDestination(for: String.self) { sid in
                let found = store.items.first(where: { $0.id == sid })
                ChatView(sessionId: sid, api: store.api, title: found?.displayTitle ?? "Сессия")
                    .environmentObject(app)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.createAndOpen { sid in path.append(sid) }
                    } label: {
                        if store.loading { ProgressView().scaleEffect(0.8) }
                        else { Image(systemName: "plus.bubble.fill") }
                    }
                    .disabled(store.loading)
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet()
                    .environmentObject(app)
            }
            .task {
                if store.items.isEmpty { await store.refresh() }
            }
            .onAppear {
                Task { await store.refresh() }
            }
        }
    }
}

struct SettingsSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var serverURL = ""
    @State private var savedHint = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Подключение к ноутбуку") {
                    TextField("https://cli.cherfam.ru", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                    if savedHint {
                        Text("Адрес сохранён. Для применения войдите заново.").font(.caption).foregroundStyle(Brand.accent)
                    }
                } footer: {
                    Text("По умолчанию используется https://cli.cherfam.ru — работает и из дома, и через мобильный интернет. Ноутбук должен быть включён.")
                }

                Section("Безопасность") {
                    Toggle("Запрашивать Face ID при запуске", isOn: $app.faceIDEnabled)
                    Text("Пароль и cookie хранятся в защищённой связке ключей iOS (Keychain).")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Модели") {
                    Button("Обновить список моделей (\(app.models.count))") { app.loadModels() }
                }

                Section {
                    Button("Выйти и сменить аккаунт", role: .destructive) {
                        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !url.isEmpty { app.api.baseURLString = url }
                        dismiss()
                        app.signOut()
                    }
                }

                Section {
                    Text("Разработчик: ChDV  •  © ChDV")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !url.isEmpty {
                            app.api.baseURLString = url
                            savedHint = true
                        }
                        dismiss()
                    }
                }
            }
            .onAppear { serverURL = app.api.baseURLString }
        }
    }
}

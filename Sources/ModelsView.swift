import SwiftUI

struct ModelsTabView: View {
    @EnvironmentObject var app: AppState
    @State private var search = ""

    private var providers: [String] {
        let set = Set(filtered.map { $0.provider.isEmpty ? "Другие" : $0.provider })
        return Array(set).sorted()
    }

    private var filtered: [ModelOption] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return app.models }
        return app.models.filter { $0.display.lowercased().contains(q) || $0.alias.lowercased().contains(q) || $0.provider.lowercased().contains(q) }
    }

    private func contextText(_ size: Int) -> String {
        if size >= 1_000_000 { return String(format: "%.1fM контекст", Double(size) / 1_000_000) }
        if size >= 1_000 { return "\(size / 1_000)K контекст" }
        return size > 0 ? "\(size)" : ""
    }

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Основной выбор"), footer: Text("Здесь выбирается модель по умолчанию для сообщений из приложения. В самом чате модель можно сменить чипом над полем ввода.")) {
                    Button {
                        app.selectedModel = ""
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Модель по умолчанию сервера").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text("Берётся из конфига chdv-cli (сейчас AIShop)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if app.selectedModel.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                        }
                    }
                }

                ForEach(providers, id: \.self) { provider in
                    Section(header: Text(provider)) {
                        ForEach(filtered.filter { ($0.provider.isEmpty ? "Другие" : $0.provider) == provider }) { m in
                            Button {
                                app.selectedModel = m.alias
                            } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(m.display).font(.subheadline).foregroundStyle(.primary)
                                        Text(m.alias).font(.caption2).foregroundStyle(.secondary)
                                        Text(contextText(m.maxContext)).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if app.selectedModel == m.alias {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(tr("Модели", "Models"))
            .searchable(text: $search, prompt: "Поиск модели или провайдера")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { app.loadModels() } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            .task {
                if app.models.isEmpty { app.loadModels() }
            }
        }
    }
}

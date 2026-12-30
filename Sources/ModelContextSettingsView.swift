import SwiftUI

extension APIClient {
    func hubProviderConfig() async -> (types: [String: String], models: [[String: Any]]) {
        guard let d = try? await request(path: "/config", timeout: 20) else { return ([:], []) }
        var types: [String: String] = [:]
        for (k, v) in d.dict("providers") {
            if let dict = v as? [String: Any] { types[k] = dict.s("type") }
        }
        let rawModels = d.dict("models")
        var list: [[String: Any]] = []
        for (_, v) in rawModels {
            if let m = v as? [String: Any] { list.append(m) }
        }
        return (types, list)
    }

    func hubUpdateModelContext(provider: String, modelId: String, maxContext: Int) async throws {
        let cfg = await hubProviderConfig()
        let providerModels = cfg.models.filter { $0.s("provider") == provider }
        guard !providerModels.isEmpty else {
            throw ClientError(message: "Провайдер \(provider) не найден в конфиге сервера")
        }
        var wire: [[String: Any]] = []
        var found = false
        for m in providerModels {
            let mid = m.s("model")
            var item: [String: Any] = [
                "model": mid,
                "max_context_size": mid == modelId ? maxContext : (m.i("maxContextSize") ?? 0)
            ]
            let dn = m.s("displayName")
            if !dn.isEmpty { item["display_name"] = dn }
            if let caps = m["capabilities"] as? [String], !caps.isEmpty { item["capabilities"] = caps }
            if let efforts = m["supportEfforts"] as? [String], !efforts.isEmpty { item["support_efforts"] = efforts }
            if let out = m.i("maxOutputSize"), out > 0 { item["max_output_size"] = out }
            if mid == modelId { found = true }
            wire.append(item)
        }
        guard found else {
            throw ClientError(message: "Модель \(modelId) не найдена у провайдера \(provider)")
        }
        let type = cfg.types[provider] ?? "openai"
        _ = try await request(path: "/providers/\(provider)", method: "PUT", body: [
            "type": type,
            "models": wire
        ], timeout: 60)
    }
}

struct ModelContextSettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var editTarget: ModelOption?
    @State private var editValue = ""
    @State private var busyId: String?
    @State private var message = ""

    private var models: [ModelOption] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let base = app.models
        if q.isEmpty { return base }
        return base.filter { $0.display.lowercased().contains(q) || $0.alias.lowercased().contains(q) }
    }

    private var grouped: [(vendor: String, items: [ModelOption])] {
        var dict: [String: [ModelOption]] = [:]
        for m in models { dict[ModelMetaStore.vendorName(for: m), default: []].append(m) }
        return dict.keys.sorted().map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        List {
            Section(footer: Text("Размер контекста хранится в конфиге chdv-cli на сервере (max_context_size у модели). Изменение применяется к новым запросам.")) {
                if !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(Brand.accent)
                }
                TextField("Поиск модели", text: $query)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            }
            ForEach(grouped, id: \.vendor) { group in
                Section(header: HStack(spacing: 6) {
                    let v = ModelMetaStore.vendor(byName: group.vendor)
                    if !v.icon.isEmpty { Image(v.icon).resizable().scaledToFit().frame(width: 18, height: 18) }
                    Text(group.vendor)
                }) {
                    ForEach(group.items) { m in
                        Button {
                            editTarget = m
                            editValue = "\(m.maxContext)"
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.display).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                                    Text(m.alias).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if busyId == m.alias {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Text(m.maxContext > 0 ? "\(m.maxContext)" : "—")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Контекст моделей")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Размер контекста", isPresented: Binding(get: { editTarget != nil }, set: { if !$0 { editTarget = nil } })) {
            TextField("Например, 198000", text: $editValue)
                .keyboardType(.numberPad)
            Button("Сохранить") {
                if let target = editTarget { Task { await save(target) } }
            }
            Button("Отмена", role: .cancel) { editTarget = nil }
        } message: {
            if let t = editTarget {
                Text("\(t.display) — максимальный размер контекста в токенах")
            }
        }
        .task {
            if app.models.isEmpty { app.loadModels() }
        }
    }

    private func save(_ m: ModelOption) async {
        let cleaned = editValue.filter { $0.isNumber }
        guard let value = Int(cleaned), value > 0 else {
            message = "Нужно положительное целое число"
            editTarget = nil
            return
        }
        let provider = m.provider
        let modelId = ModelMetaStore.modelId(m)
        editTarget = nil
        busyId = m.alias
        message = ""
        do {
            try await app.api.hubUpdateModelContext(provider: provider, modelId: modelId, maxContext: value)
            await app.refreshModelsAsync()
            message = "Сохранено: \(m.display) → \(value) токенов"
        } catch {
            message = "Не удалось сохранить: \(error.localizedDescription)"
        }
        busyId = nil
    }
}

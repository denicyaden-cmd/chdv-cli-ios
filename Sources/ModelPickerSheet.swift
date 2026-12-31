import SwiftUI
struct ModelPickerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    private var grouped: [(vendor: String, items: [ModelOption])] {
        var dict: [String: [ModelOption]] = [:]
        for m in app.models { dict[ModelMetaStore.vendorName(for: m), default: []].append(m) }
        return dict.keys.sorted().map { ($0, dict[$0] ?? []) }
    }

    private func emblem(_ m: ModelOption, size: CGFloat) -> some View {
        let vendor = ModelMetaStore.vendor(for: m)
        return ZStack {
            if !vendor.icon.isEmpty {
                Circle().fill(Color.white.opacity(0.07))
                Circle().strokeBorder(Color(hex: vendor.color).opacity(0.35), lineWidth: 1)
                Image(vendor.icon).resizable().interpolation(.high).antialiased(true).scaledToFit().frame(width: size * 0.68, height: size * 0.68)
            } else {
                Circle().fill(Color(hex: vendor.color).opacity(0.22))
                Image(systemName: "cube.fill").font(.caption).foregroundStyle(Color(hex: vendor.color))
            }
        }
        .frame(width: size, height: size)
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    app.selectedModel = ""
                    dismiss()
                } label: {
                    HStack {
                        Text("По умолчанию (конфиг сервера)").foregroundStyle(.primary)
                        Spacer()
                        if app.selectedModel.isEmpty { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                    }
                }
                ForEach(grouped, id: \.vendor) { group in
                    Section(header: HStack(spacing: 6) {
                        let v = ModelMetaStore.vendor(byName: group.vendor)
                        if !v.icon.isEmpty { Image(v.icon).resizable().scaledToFit().frame(width: 18, height: 18) }
                        Text(group.vendor)
                    }) {
                        ForEach(group.items) { m in
                            Button {
                                app.selectedModel = m.alias
                                dismiss()
                            } label: {
                                HStack(alignment: .center, spacing: 10) {
                                    emblem(m, size: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.display).font(.subheadline).foregroundStyle(.primary)
                                        Text(m.alias).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if app.selectedModel == m.alias { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Выбор модели")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task {
                if app.models.isEmpty { app.loadModels() }
            }
        }
    }
}

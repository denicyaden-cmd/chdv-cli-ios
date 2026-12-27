import SwiftUI
struct ModelPickerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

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
                Section(header: Text("Доступные модели")) {
                    ForEach(app.models) { m in
                        Button {
                            app.selectedModel = m.alias
                            dismiss()
                        } label: {
                            HStack(alignment: .top) {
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

import SwiftUI

struct ModelPickerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private func cleanName(_ s: String) -> String {
        if let r = s.range(of: "·") {
            let t = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return t }
        }
        return s
    }

    private var filtered: [ModelOption] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return app.models }
        return app.models.filter { $0.display.lowercased().contains(q) || $0.alias.lowercased().contains(q) }
    }

    private var grouped: [(vendor: String, items: [ModelOption])] {
        var dict: [String: [ModelOption]] = [:]
        for m in filtered { dict[ModelMetaStore.vendorName(for: m), default: []].append(m) }
        return dict.keys.sorted().map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        ZStack {
            Color(hex: Brand.palette.bg).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        searchField
                        defaultCard
                        ForEach(grouped, id: \.vendor) { group in
                            vendorSection(group.vendor, group.items)
                        }
                        footerNote
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 30)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
        .task {
            if app.models.isEmpty { app.loadModels() }
        }
    }

    private var header: some View {
        ZStack {
            Text("Модели")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.primary)
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(.secondary)
            TextField("Найти модель или ID", text: $query)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .tint(Brand.accent)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    private var defaultCard: some View {
        let on = app.selectedModel.isEmpty
        return Button {
            app.selectedModel = ""
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "cpu")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text("По умолчанию сервера")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                    Text("Модель из конфига chdv-cli")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if on { checkMark }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var checkMark: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Brand.cyan)
    }

    private func vendorSection(_ vendorName: String, _ items: [ModelOption]) -> some View {
        let vendor = ModelMetaStore.vendor(byName: vendorName)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if !vendor.icon.isEmpty {
                    Image(vendor.icon).resizable().interpolation(.high).antialiased(true).scaledToFit().frame(width: 18, height: 18)
                }
                Text(vendorName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, m in
                    modelRow(m)
                    if idx < items.count - 1 {
                        Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.leading, 44)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }

    private func modelRow(_ m: ModelOption) -> some View {
        let vendor = ModelMetaStore.vendor(for: m)
        let meta = ModelMetaStore.meta(for: m)
        let isSel = app.selectedModel == m.alias
        return Button {
            app.selectedModel = m.alias
            dismiss()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    if !vendor.icon.isEmpty {
                        Image(vendor.icon).resizable().interpolation(.high).antialiased(true).scaledToFit().frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "cube.fill").font(.caption).foregroundStyle(Color(hex: vendor.color))
                    }
                }
                .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cleanName(m.display))
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(m.alias)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let mult = meta?.mult {
                    Text("×\(ModelMetaStore.formatMult(mult))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Brand.cyan)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Brand.cyan.opacity(0.16)))
                }
                Spacer(minLength: 4)
                if isSel { checkMark }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footerNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle").font(.caption)
            Text("Модели подключаются через сервер ai.cherfam.ru")
                .font(.caption2)
        }
        .foregroundStyle(.secondary)
        .padding(.leading, 4)
        .padding(.top, 2)
    }
}

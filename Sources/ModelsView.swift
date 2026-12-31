import SwiftUI
import UIKit

enum ModelCatalogLogic {

    static func fullTokens(_ n: Int) -> String {
        let s = String(abs(n))
        var out = ""
        for (i, ch) in s.enumerated() {
            if i > 0 && (s.count - i) % 3 == 0 { out.append(" ") }
            out.append(ch)
        }
        return (n < 0 ? "−" : "") + out
    }

    static func compactTokens(_ n: Int) -> String {
        let d = Double(abs(n))
        let fmt: (Double, String) -> String = { v, u in
            String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") + " " + u
        }
        let body: String
        if d >= 1_000_000_000 { body = String(format: "%.2f млрд", d / 1_000_000_000).replacingOccurrences(of: ".", with: ",") }
        else if d >= 1_000_000 { body = fmt(d / 1_000_000, "млн") }
        else if d >= 10_000 { body = fmt(d / 1_000, "тыс.") }
        else { body = String(abs(n)) }
        return (n < 0 ? "−" : "") + body
    }

    static func searchBlob(_ m: ModelOption) -> String {
        "\(m.display) \(m.alias) \(m.provider)".lowercased()
    }

    static func isFast(_ m: ModelOption) -> Bool {
        let s = searchBlob(m)
        return ["flash", "haiku", "mini", "lite", "turbo", "fast"].contains(where: { s.contains($0) })
    }

    static func isPower(_ m: ModelOption) -> Bool {
        let s = searchBlob(m)
        return ["opus", "fable", "pro", "o1", "o3", "thinking", "deepseek-r"].contains(where: { s.contains($0) })
    }

    static func badgeHex(_ m: ModelOption) -> String {
        let s = searchBlob(m)
        if s.contains("claude") || s.contains("anthropic") { return "D97757" }
        if s.contains("deepseek") { return "4D6BFE" }
        if s.contains("gemini") || s.contains("google") { return "38BDF8" }
        if s.contains("kimi") || s.contains("moonshot") { return "8B5CF6" }
        if s.contains("openai") || s.contains("gpt") || s.contains("o1") || s.contains("o3") { return "10A37F" }
        return "1A8CFF"
    }

    static func filter(models: [ModelOption], query: String, filter: String, favorites: Set<String>) -> [ModelOption] {
        var out = models
        switch filter {
        case "fav": out = out.filter { favorites.contains($0.alias) }
        case "fast": out = out.filter { isFast($0) }
        case "power": out = out.filter { isPower($0) }
        default:
            if filter.hasPrefix("prov:") {
                let p = String(filter.dropFirst(5))
                out = out.filter { ($0.provider.isEmpty ? "Другие" : $0.provider) == p }
            } else if filter.hasPrefix("vendor:") {
                let v = String(filter.dropFirst(7))
                out = out.filter { ModelMetaStore.vendorName(for: $0) == v }
            }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty { out = out.filter { searchBlob($0).contains(q) } }
        return out
    }
}

struct ModelsTabView: View {
    @EnvironmentObject var app: AppState
    @State private var search = ""
    @State private var filter = "all"
    @State private var favorites: Set<String> = []
    @State private var expanded: Set<String> = []
    @State private var isRefreshing = false
    @State private var hasLoadedOnce = false
    @State private var lastUpdated: Date?
    @State private var serverDefaultModel = ""
    @State private var toast: String?
    @State private var balances: ProviderBalancesSummary?
    @State private var balanceLoading = false
    @State private var balanceError = ""
    @State private var expandedBalances: Set<String> = []

    private var accentIsLight: Bool { ThemeManager.isLightHex(Brand.palette.accent) }

    private var allVendors: [String] {
        let set = Set(app.models.map { ModelMetaStore.vendorName(for: $0) })
        return set.sorted()
    }

    private var uniqueModels: [ModelOption] {
        var seen = Set<String>()
        var out: [ModelOption] = []
        let ordered = app.models.sorted { a, b in
            let pa = a.provider == "AIShop" ? 0 : 1
            let pb = b.provider == "AIShop" ? 0 : 1
            if pa != pb { return pa < pb }
            return a.alias < b.alias
        }
        for m in ordered {
            let id = ModelMetaStore.modelId(m)
            if seen.contains(id) { continue }
            seen.insert(id)
            out.append(m)
        }
        return out
    }

    private var filtered: [ModelOption] {
        ModelCatalogLogic.filter(models: uniqueModels, query: search, filter: filter, favorites: favorites)
    }

    private var vendorsInFiltered: [String] {
        if filter.hasPrefix("vendor:") { return [String(filter.dropFirst(7))] }
        let set = Set(filtered.map { ModelMetaStore.vendorName(for: $0) })
        return set.sorted()
    }

    private var heroModel: ModelOption? {
        if !app.selectedModel.isEmpty {
            if let m = app.models.first(where: { $0.alias == app.selectedModel }) { return m }
            return nil
        }
        guard !serverDefaultModel.isEmpty else { return nil }
        return app.models.first(where: { $0.alias == serverDefaultModel })
            ?? app.models.first(where: { $0.alias.hasSuffix("/" + serverDefaultModel) })
            ?? app.models.first(where: { $0.display.lowercased() == serverDefaultModel.lowercased() })
    }

    private func contextShort(_ size: Int) -> String {
        if size >= 1_000_000 { return String(format: "%.1fM", Double(size) / 1_000_000) }
        if size >= 1_000 { return "\(size / 1_000)K" }
        return size > 0 ? "\(size)" : "—"
    }

    private func emblem(_ m: ModelOption, size: CGFloat) -> some View {
        let vendor = ModelMetaStore.vendor(for: m)
        let hex = vendor.color
        let letter = String(m.display.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        return ZStack {
            if !vendor.icon.isEmpty {
                Circle().fill(Color.white.opacity(0.07))
                Circle().strokeBorder(Color(hex: hex).opacity(0.35), lineWidth: 1)
                Image(vendor.icon)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFit()
                    .frame(width: size * 0.68, height: size * 0.68)
            } else {
                Circle().fill(LinearGradient(colors: [Color(hex: hex).opacity(0.85), Color(hex: hex).opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(letter.isEmpty ? "✦" : letter).font(.system(size: size * 0.44, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }


    private var activeProviderName: String {
        heroModel?.provider ?? ""
    }

    private var balanceCard: some View {
        let accent = Brand.accent
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "creditcard.fill").font(.caption)
                    Text("БАЛАНС ТОКЕНОВ").font(.caption2.weight(.bold)).tracking(1.2)
                    Spacer()
                    if balanceLoading { ProgressView().scaleEffect(0.7).tint(.white) }
                    Button {
                        Task { await loadBalances() }
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.caption).foregroundStyle(.white.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white.opacity(0.9))
                if let b = balances {
                    Text(ModelCatalogLogic.fullTokens(b.total))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.55).lineLimit(1)
                    HStack {
                        if b.spentToday > 0 {
                            Text("−\(ModelCatalogLogic.compactTokens(b.spentToday)) сегодня")
                                .font(.caption.weight(.semibold)).foregroundStyle(Color(hex: "FFE7A3"))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.24)))
                        }
                        Spacer()
                        Text("•••• \(activeProviderName.isEmpty ? "AI" : activeProviderName)")
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                    HStack {
                        Text("обновляется раз в 5 мин").font(.caption2).foregroundStyle(.white.opacity(0.65))
                        Spacer()
                        if b.updated.timeIntervalSince1970 > 0 {
                            Text(b.updated.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.white.opacity(0.65))
                        }
                    }
                } else if !balanceError.isEmpty {
                    HStack {
                        Text(balanceError).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                        Spacer()
                        Button("Повторить") { Task { await loadBalances() } }.font(.caption.weight(.semibold)).foregroundStyle(.white)
                    }
                } else {
                    Text("Загружаю балансы провайдеров…").font(.caption).foregroundStyle(.white.opacity(0.8))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "1C2B4D"), Color(hex: "0D1322")], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [accent.opacity(0.5), Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Circle().fill(Color.white.opacity(0.05)).frame(width: 180, height: 180).offset(x: 115, y: -62)
                    Circle().fill(Color.white.opacity(0.04)).frame(width: 120, height: 120).offset(x: 55, y: 80)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
            if let b = balances {
                VStack(spacing: 2) {
                    ForEach(b.providers) { p in providerBalanceRow(p, isActive: !activeProviderName.isEmpty && p.name.lowercased() == activeProviderName.lowercased()) }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func providerBalanceRow(_ p: ProviderBalanceVM, isActive: Bool) -> some View {
        let open = expandedBalances.contains(p.name)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(!p.ok ? Color.red : (p.stale ? Color.orange : Color.green)).frame(width: 7, height: 7)
                Text(p.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                if isActive {
                    Text("текущий").font(.caption2.weight(.semibold)).foregroundStyle(Brand.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Brand.accent.opacity(0.14)))
                }
                Spacer()
                Text(ModelCatalogLogic.fullTokens(p.balance)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(.primary)
                if !p.topModels.isEmpty {
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if p.spentToday > 0 || p.requestsToday > 0 {
                Text("расход сегодня: \(ModelCatalogLogic.compactTokens(p.spentToday)) · запросов: \(p.requestsToday)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if open && !p.topModels.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(p.topModels) { m in
                        HStack {
                            Text(m.model).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(ModelCatalogLogic.fullTokens(m.tokens)).font(.caption2.monospacedDigit()).foregroundStyle(.primary)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if p.topModels.isEmpty { return }
            withAnimation(.easeInOut(duration: 0.18)) {
                if expandedBalances.contains(p.name) { expandedBalances.remove(p.name) } else { expandedBalances.insert(p.name) }
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.selectedModel.isEmpty ? "ПО УМОЛЧАНИЮ СЕРВЕРА" : "ТВОЙ ВЫБОР В ПРИЛОЖЕНИИ")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(Brand.accent)
                Spacer()
                Image(systemName: "sparkles").font(.subheadline).foregroundStyle(Brand.accent)
            }
            HStack(spacing: 14) {
                if let m = heroModel {
                    emblem(m, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.display).font(.title3.weight(.bold)).foregroundStyle(.primary).lineLimit(2)
                        Text("\(m.provider.isEmpty ? "AI" : m.provider) · контекст \(contextShort(m.maxContext))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    ZStack {
                        Circle().fill(Brand.accent.opacity(0.2))
                        Image(systemName: "server.rack").font(.title3).foregroundStyle(Brand.accent)
                    }
                    .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(serverDefaultModel.isEmpty ? (app.selectedModel.isEmpty ? "Модель из конфига сервера" : app.selectedModel) : serverDefaultModel)
                            .font(.headline).foregroundStyle(.primary).lineLimit(2)
                        Text("Название подтянется из /models и /config").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if !app.selectedModel.isEmpty {
                Button {
                    select("", name: "модель по умолчанию сервера")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward.circle")
                        Text("Вернуть выбор конфига сервера").font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Brand.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Brand.accent.opacity(0.20), Brand.card], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Brand.accent.opacity(0.38), lineWidth: 1))
        )
    }

    private var serverDefaultRow: some View {
        Button {
            select("", name: "модель по умолчанию сервера")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "gearshape.2.fill").font(.body).foregroundStyle(Brand.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("По умолчанию сервера").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("Берётся из конфига chdv-cli\(serverDefaultModel.isEmpty ? "" : " (\(serverDefaultModel))")")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                selectionMark(app.selectedModel.isEmpty)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.card))
        }
        .buttonStyle(.plain)
    }

    private func chip(title: String, icon: String?, value: String) -> some View {
        let active = filter == value
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { filter = value }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.caption.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(Capsule().fill(active ? Brand.accent : Brand.card))
            .foregroundStyle(active ? (accentIsLight ? Color(hex: "07131A") : Color.white) : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var chipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "Все", icon: nil, value: "all")
                chip(title: "Избранное", icon: "star.fill", value: "fav")
                chip(title: "Быстрые", icon: "bolt.fill", value: "fast")
                chip(title: "Мощные", icon: "brain.head.profile", value: "power")
                ForEach(allVendors, id: \.self) { p in
                    chip(title: p, icon: nil, value: "vendor:" + p)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func selectionMark(_ on: Bool) -> some View {
        ZStack {
            if on {
                Circle().fill(Brand.accent)
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(accentIsLight ? Color(hex: "07131A") : Color.white)
            } else {
                Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
    }

    private func badges(_ m: ModelOption) -> some View {
        let meta = ModelMetaStore.meta(for: m)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("\(contextShort(m.maxContext)) контекст")
                    .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                if let mult = meta?.mult {
                    Text("×\(ModelMetaStore.formatMult(mult))")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Brand.accent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Brand.accent.opacity(0.13)))
                }
                if ModelCatalogLogic.isFast(m) {
                    Text("⚡ быстрая").font(.caption2.weight(.medium)).foregroundStyle(Brand.accent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Brand.accent.opacity(0.13)))
                }
            }
            if let r = meta?.rates, r.input > 0 || r.output > 0 {
                Text("вход ×\(ModelMetaStore.formatMult(r.input)) · выход ×\(ModelMetaStore.formatMult(r.output)) · кэш ×\(ModelMetaStore.formatMult(r.cacheRead))")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func modelCard(_ m: ModelOption) -> some View {
        let isSel = app.selectedModel == m.alias
        let isFav = favorites.contains(m.alias)
        return HStack(spacing: 12) {
            HStack(spacing: 12) {
                emblem(m, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(m.display).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(m.alias).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    badges(m)
                }
            }
            Spacer(minLength: 6)
            Button {
                toggleFavorite(m.alias)
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.body).foregroundStyle(isFav ? Color(hex: "F5C451") : Color.secondary.opacity(0.5))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            selectionMark(isSel)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Brand.card)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(isSel ? Brand.accent.opacity(0.65) : Color.white.opacity(0.06), lineWidth: isSel ? 1.4 : 1))
        )
        .contentShape(Rectangle())
        .onTapGesture { select(m.alias, name: m.display) }
        .contextMenu {
            Button { toggleFavorite(m.alias) } label: { Label(isFav ? "Убрать из избранного" : "В избранное", systemImage: isFav ? "star.slash" : "star") }
            Button { UIPasteboard.general.string = m.alias } label: { Label("Скопировать ID модели", systemImage: "doc.on.doc") }
        }
    }

    private func sectionView(_ vendorName: String) -> some View {
        let allItems = filtered.filter { ModelMetaStore.vendorName(for: $0) == vendorName }
        let showAll = expanded.contains(vendorName) || filter != "all" || !search.trimmingCharacters(in: .whitespaces).isEmpty
        let visibleItems = showAll ? allItems : Array(allItems.prefix(8))
        let vendor = ModelMetaStore.vendor(byName: vendorName)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    if !vendor.icon.isEmpty {
                        Circle().fill(Color.white.opacity(0.07))
                        Circle().strokeBorder(Color(hex: vendor.color).opacity(0.35), lineWidth: 1)
                        Image(vendor.icon).resizable().interpolation(.high).antialiased(true).scaledToFit().frame(width: 20, height: 20)
                    } else {
                        Circle().fill(Color(hex: vendor.color).opacity(0.22))
                        Image(systemName: "cube.fill").font(.caption).foregroundStyle(Color(hex: vendor.color))
                    }
                }
                .frame(width: 28, height: 28)
                Text(vendorName).font(.headline).foregroundStyle(.primary)
                Text("\(allItems.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Color.primary.opacity(0.08)))
                Spacer()
            }
            .padding(.horizontal, 2)
            ForEach(visibleItems) { m in modelCard(m) }
            if !showAll && allItems.count > 8 {
                Button {
                    withAnimation { _ = expanded.insert(vendorName) }
                } label: {
                    HStack {
                        Text("Показать ещё \(allItems.count - 8)").font(.subheadline.weight(.medium)).foregroundStyle(Brand.accent)
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption).foregroundStyle(Brand.accent)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Brand.accent.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    private var skeletonView: some View {
        VStack(spacing: 12) {
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 18).fill(Brand.card).frame(height: 88).opacity(0.7)
            }
        }
        .redacted(reason: .placeholder)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: filter == "fav" ? "star" : "magnifyingglass").font(.largeTitle).foregroundStyle(Brand.accent)
            Text(filter == "fav" ? "В избранном пока пусто" : "Модели не найдены").font(.headline).foregroundStyle(.primary)
            Text(filter == "fav" ? "Нажми ☆ на карточке модели, чтобы закрепить её здесь." : "Попробуй другой запрос или сбрось фильтры.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Сбросить фильтры") { search = ""; filter = "all" }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.accent)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }

    private func headerSubtitle() -> String {
        let base = "\(app.models.count) моделей"
        if isRefreshing { return base + " · обновляю…" }
        if let lastUpdated { return base + " · обновлено в " + lastUpdated.formatted(date: .omitted, time: .shortened) }
        return base + " · готово"
    }

    private var customHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Модели").font(.system(size: 34, weight: .bold)).foregroundStyle(.primary)
                    Text(headerSubtitle()).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.headline)
                        .foregroundStyle(Brand.accent)
                        .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                        .animation(isRefreshing ? Animation.linear(duration: 1).repeatForever(autoreverses: false) : Animation.easeOut(duration: 0.2), value: isRefreshing)
                        .frame(width: 42, height: 42)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
                }
                .buttonStyle(.plain).disabled(isRefreshing)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(.secondary)
                TextField("Найти модель, ID или провайдера", text: $search)
                    .foregroundStyle(.primary).tint(Brand.accent)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
        }
        .padding(.top, 4)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: Brand.palette.bg).ignoresSafeArea()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        customHeader.padding(.horizontal, 16)
                        heroCard.padding(.horizontal, 16)
                        serverDefaultRow.padding(.horizontal, 16)
                        balanceCard.padding(.horizontal, 16)
                        chipBar.padding(.vertical, 2)
                        if app.models.isEmpty && !hasLoadedOnce {
                            skeletonView.padding(.horizontal, 16)
                        } else if filtered.isEmpty {
                            emptyView.padding(.horizontal, 16)
                        } else {
                            ForEach(vendorsInFiltered, id: \.self) { p in
                                sectionView(p).padding(.horizontal, 16)
                            }
                        }
                        Color.clear.frame(height: 24)
                    }
                    .padding(.top, 4)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .background(Capsule().fill(Brand.card).shadow(color: .black.opacity(0.35), radius: 10, y: 4))
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .task {
                loadFavorites()
                let ts = UserDefaults.standard.double(forKey: "chdv.modelsUpdatedAt")
                if ts > 0 { lastUpdated = Date(timeIntervalSince1970: ts) }
                await refresh()
            }
        }
    }

    private func loadFavorites() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: "chdv.favModels") ?? [])
    }

    private func toggleFavorite(_ alias: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            if favorites.contains(alias) { favorites.remove(alias) } else { favorites.insert(alias) }
        }
        UserDefaults.standard.set(Array(favorites), forKey: "chdv.favModels")
    }

    private func select(_ alias: String, name: String) {
        app.selectedModel = alias
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        showToast("Модель: \(name)")
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run { withAnimation { if toast == text { toast = nil } } }
        }
    }

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        await app.refreshModelsAsync()
        if let cfg = try? await app.api.request(path: "/config", timeout: 20) {
            serverDefaultModel = (cfg["default_model"] as? String) ?? (cfg["model"] as? String) ?? ""
        }
        lastUpdated = Date()
        if let lastUpdated { UserDefaults.standard.set(lastUpdated.timeIntervalSince1970, forKey: "chdv.modelsUpdatedAt") }
        isRefreshing = false
        hasLoadedOnce = true
        await loadBalances()
    }

    private func loadBalances() async {
        balanceLoading = true
        do {
            balances = try await app.api.providerBalances()
            balanceError = ""
        } catch {
            if balances == nil { balanceError = "Не удалось получить баланс: \(error.localizedDescription)" }
        }
        balanceLoading = false
    }
}

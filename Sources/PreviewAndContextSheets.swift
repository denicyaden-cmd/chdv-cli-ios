import SwiftUI
import WebKit

final class WebViewHolder: ObservableObject {
    weak var web: WKWebView?
}

struct WebViewWrap: UIViewRepresentable {
    let url: URL?
    var reloadTick: Int
    let holder: WebViewHolder

    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView(frame: .zero)
        w.allowsBackForwardNavigationGestures = true
        holder.web = w
        return w
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let key = String(describing: url) + "|" + String(reloadTick)
        if context.coordinator.lastLoadedKey != key, let u = url {
            context.coordinator.lastLoadedKey = key
            uiView.load(URLRequest(url: u))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var lastLoadedKey = "" }
}

struct WebPreviewSheet: View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var holder = WebViewHolder()
    var onScreenshot: (Data) -> Void

    @State private var address = "http://192.168.31.204:8452"
    @State private var loadedURL: URL?
    @State private var reloadTick = 0
    @State private var errText = ""

    private let presets: [(String, String)] = [
        ("Панель Ядро", "https://192.168.31.204:8471"),
        ("Облако", "https://192.168.31.204:8444"),
        ("Дашборд", "http://192.168.31.204:8452"),
        ("МИС", "https://192.168.31.204:8453"),
        ("lv.cherfam.ru", "https://lv.cherfam.ru")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("http://192.168.31.204:порт или https://…", text: $address)
                            .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
                            .font(.footnote).padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 10))
                        Button("Открыть") { open(address) }.font(.subheadline.weight(.semibold)).tint(Brand.accent)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(presets, id: \.0) { p in
                                Button(p.0) { address = p.1; open(p.1) }
                                    .font(.caption).padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color.secondary.opacity(0.12)).clipShape(Capsule())
                            }
                        }
                    }
                }
                .padding(10)

                WebViewWrap(url: loadedURL, reloadTick: reloadTick, holder: holder)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !errText.isEmpty { Text(errText).font(.caption2).foregroundStyle(.orange).padding(.horizontal, 10) }

                HStack(spacing: 14) {
                    Button { reloadTick += 1 } label: { Image(systemName: "arrow.clockwise") }
                    Spacer()
                    Button {
                        guard let web = holder.web else { errText = "Открой страницу для снимка"; return }
                        web.takeSnapshot(with: nil) { img, _ in
                            DispatchQueue.main.async {
                                if let img, let data = img.jpegData(compressionQuality: 0.82) {
                                    onScreenshot(data)
                                    dismiss()
                                } else {
                                    errText = "Не удалось снять снимок"
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "camera.viewfinder")
                            Text("Скриншот в чат").font(.caption.weight(.semibold))
                        }
                    }
                    .disabled(loadedURL == nil)
                }
                .font(.subheadline).padding(.horizontal, 14).padding(.vertical, 12)
            }
            .navigationTitle("Живое превью")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .onAppear { open(address) }
        }
    }

    private func open(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "http://" + s }
        guard let u = URL(string: s), u.host != nil else { errText = "Некорректный адрес"; return }
        errText = ""
        address = s
        if loadedURL?.absoluteString == s { reloadTick += 1 } else { loadedURL = u }
    }
}

struct ContextGroupRow: Identifiable {
    var id: String { role }
    let role: String
    let label: String
    let count: Int
    let tokens: Int
}

struct ContextSummaryData {
    let used: Int
    let maxTokens: Int
    let groups: [ContextGroupRow]
}

struct ContextHealthSheet: View {
    let sessionId: String
    let api: APIClient
    let workspaceRoot: String
    let model: String
    let permissionMode: String
    let thinking: String
    let handoffText: String
    var onNewSession: (String) -> Void

    @State private var summary: ContextSummaryData?
    @State private var busy = false
    @State private var message = ""
    @State private var confirmNew = false
    @Environment(\.dismiss) private var dismissEnv

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let s = summary {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(s.used.formatted()) / \(s.maxTokens.formatted())").font(.title3.weight(.bold)).foregroundStyle(.primary)
                                Spacer()
                                Text("\(percent(s))%").font(.title3.weight(.bold)).foregroundStyle(Brand.accent)
                            }
                            GeometryReader { g in
                                HStack(spacing: 0) {
                                    ForEach(Array(s.groups.enumerated()), id: \.offset) { i, gr in
                                        Rectangle().fill(barColor(i)).frame(width: segmentWidth(gr, totalW: g.size.width, totalT: max(1, s.used)))
                                    }
                                }
                            }
                            .frame(height: 14)
                            .clipShape(Capsule())

                            ForEach(Array(s.groups.enumerated()), id: \.offset) { i, gr in
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 3).fill(barColor(i)).frame(width: 10, height: 10)
                                    Text(gr.label).font(.subheadline).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(gr.tokens.formatted()) ток.").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    Text("\(pctOfGroup(gr.tokens, s.used))%").font(.caption2).foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                                }
                            }
                            Text("Точные данные счётчика контекста сервера: сколько занимают системные инструкции, схемы инструментов, ответы и вывод команд.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 18))

                        VStack(spacing: 10) {
                            Button { Task { await doCompact() } } label: {
                                HStack {
                                    if busy { ProgressView().scaleEffect(0.8) }
                                    Label("Сжать историю (/compact)", systemImage: "arrow.down.right.and.arrow.up.left")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(Color.secondary.opacity(0.14)).foregroundStyle(.primary).clipShape(RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).disabled(busy)

                            Button { confirmNew = true } label: {
                                Label("Чистая сессия с саммари", systemImage: "sparkles.rectangle.stack")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                                    .background(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).disabled(busy)
                            Text("Если чат разросся и сжатие уже не помогает: создаст новую чистую сессию в той же папке, передаст туда цели, задачи, список правок и последние ответы. Старая сессия останется нетронутой в списке.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(spacing: 10) { ProgressView(); Text("Читаю состав контекста…").font(.caption).foregroundStyle(.secondary) }.padding(40)
                    }
                    if !message.isEmpty { Text(message).font(.caption).foregroundStyle(Brand.accent) }
                }
                .padding(16)
            }
            .navigationTitle("Контекст диалога")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismissSheet() } }
            }
            .alert("Начать чистую сессию с саммари?", isPresented: $confirmNew) {
                Button("Отмена", role: .cancel) {}
                Button("Создать и открыть") { Task { await doNewWithSummary() } }
            } message: {
                Text("Создастся новая сессия в папке \(workspaceRoot). Агент продолжит работу с переданной выжимки, а текущий чат останется в списке сессий.")
            }
            .task { await load() }
        }
    }

    private func dismissSheet() { dismissEnv() }

    private func percent(_ s: ContextSummaryData) -> Int {
        s.maxTokens > 0 ? Int(Double(s.used) / Double(s.maxTokens) * 100) : 0
    }

    private func pctOfGroup(_ t: Int, _ total: Int) -> Int { total > 0 ? Int(Double(t) / Double(total) * 100) : 0 }

    private func segmentWidth(_ gr: ContextGroupRow, totalW: CGFloat, totalT: Int) -> CGFloat {
        CGFloat(gr.tokens) / CGFloat(max(1, totalT)) * max(0, totalW - 0)
    }

    private func barColor(_ i: Int) -> Color {
        let palette: [Color] = [Brand.accent, .purple, .orange, .pink, .teal, .indigo, .mint]
        return palette[i % palette.count]
    }

    private func load() async {
        do {
            let d = try await api.request(path: "/sessions/\(sessionId)/context/summary", timeout: 25)
            let tok = d.dict("tokens")
            let used = tok.i("used") ?? 0
            let maxT = tok.i("max") ?? 0
            let groups = d.arr("groups").map { g in
                let r = g.s("role")
                return ContextGroupRow(role: r, label: FeatureLogic.contextGroupLabel(r), count: g.i("count") ?? 0, tokens: g.i("tokens") ?? 0)
            }.sorted { $0.tokens > $1.tokens }
            summary = ContextSummaryData(used: used, maxTokens: maxT, groups: groups)
        } catch {
            message = error.localizedDescription
        }
    }

    private func doCompact() async {
        busy = true
        do {
            try await api.runSessionAction(sessionId: sessionId, action: "compact", body: [:])
            message = "Сжатие контекста запущено — оно применится после завершения текущего хода (или сразу, если сессия свободна)."
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            await load()
        } catch {
            message = "Не удалось сжать: \(error.localizedDescription)"
        }
        busy = false
    }

    private func doNewWithSummary() async {
        busy = true
        do {
            let sid = try await api.createSessionExtended(workspaceRoot: workspaceRoot.isEmpty ? "/home/denya" : workspaceRoot)
            await api.tagSessionIOS(sessionId: sid, maxNotify: false)
            let prompt = "Это новая чистая сессия с перенесённой выжимкой контекста из предыдущего разговора. Не начинай с нуля и не повторяй уже сделанное — продолжи с учётом этого контекста. Вот выжимка:\n\n" + handoffText
            _ = try await api.sendPrompt(sessionId: sid, text: prompt, model: model, permissionMode: permissionMode, planMode: false, thinking: thinking, attachments: [])
            dismissSheet()
            onNewSession(sid)
        } catch {
            message = "Не удалось создать сессию: \(error.localizedDescription)"
        }
        busy = false
    }
}

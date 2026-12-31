import SwiftUI

struct ToolMediaStripView: View {
    let media: [MediaRef]
    let sessionId: String
    let api: APIClient

    private var images: [MediaRef] { media.filter { $0.isImage && !$0.fileId.isEmpty } }
    private var files: [MediaRef] { media.filter { !$0.isImage && !$0.fileId.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if images.count == 1, let m = images.first {
                InlineToolImage(m: m, sessionId: sessionId, api: api, maxHeight: 250, maxWidth: 320) { img in
                    ImageViewerPresenter.present(img)
                }
            } else if images.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, m in
                            InlineToolImage(m: m, sessionId: sessionId, api: api, maxHeight: 150, maxWidth: 210) { img in
                                ImageViewerPresenter.present(img)
                            }
                        }
                    }
                }
            }
            ForEach(files, id: \.fileId) { f in
                Button {
                    Task { await openFile(f) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.fill").font(.caption2).foregroundStyle(Brand.cyan)
                        Text(f.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func openFile(_ f: MediaRef) async {
        guard let (data, _) = try? await api.sessionMediaData(sessionId: sessionId, fileId: f.fileId) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(f.name.isEmpty ? "file" : f.name)
        try? data.write(to: url)
        QuickLookPresenter.present(url: url)
    }
}

struct InlineToolImage: View {
    let m: MediaRef
    let sessionId: String
    let api: APIClient
    let maxHeight: CGFloat
    let maxWidth: CGFloat
    let onTap: (UIImage) -> Void

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Button {
            if let image { onTap(image) }
        } label: {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: maxWidth, maxHeight: maxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else if failed {
                    Label("Не удалось показать", systemImage: "exclamationmark.triangle").font(.caption2).foregroundStyle(.secondary).padding(8)
                } else {
                    RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08))
                        .frame(width: min(220, maxWidth), height: min(130, maxHeight))
                        .overlay(ProgressView().scaleEffect(0.75))
                }
            }
        }
        .buttonStyle(.plain)
        .task(id: m.fileId) {
            guard image == nil else { return }
            if let d = try? await MediaDataLoader.shared.load(api: api, sessionId: sessionId, fileId: m.fileId), let u = UIImage(data: d) {
                image = u
            } else {
                failed = true
            }
        }
    }
}

struct ToolGroupView: View {
    let entry: ChatListEntry
    let sessionId: String
    let api: APIClient
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    @AppStorage("chdv.autoFold") private var autoFold = true
    @State private var manualOpen: Bool? = nil
    @State private var expanded: Set<String> = []

    private var tools: [ChatItem] { entry.group.filter { $0.kind == .tool } }
    private var reasoningCount: Int { entry.group.count - tools.count }
    private var hasRunning: Bool { entry.group.contains(where: { $0.isRunning }) }
    private var allMedia: [MediaRef] { entry.group.flatMap { $0.mediaRefs } }

    private var isOpen: Bool { manualOpen ?? (!autoFold && !hasRunning) }

    private var headerText: String {
        var parts: [String] = []
        if !tools.isEmpty {
            let n = tools.count
            let mod10 = n % 10, mod100 = n % 100
            let word = (mod10 == 1 && mod100 != 11) ? "вызов" : ((4...14).contains(mod10) ? "вызовов" : (mod10 >= 2 && mod10 <= 4 ? "вызова" : "вызовов"))
            parts.append("\(n) \(word)")
        }
        let bashN = tools.filter { $0.toolName.lowercased().contains("bash") }.count
        if bashN > 0 { parts.append("команд: \(bashN)") }
        if reasoningCount > 0 { parts.append("размышлений: \(reasoningCount)") }
        return parts.isEmpty ? "Шаги" : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { manualOpen = !isOpen }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        if hasRunning { ProgressView().scaleEffect(0.5) }
                    }
                    .frame(width: 14, height: 14)
                    Text(hasRunning ? (headerText + " · выполняется…") : headerText)
                        .font(.system(size: 12 * fontScale))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(entry.group) { item in
                        compactRow(item)
                    }
                }
            }

            if !allMedia.isEmpty {
                ToolMediaStripView(media: allMedia, sessionId: sessionId, api: api)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func compactRow(_ item: ChatItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: item.kind == .reasoning ? "lightbulb" : (item.isError ? "xmark.circle.fill" : "terminal"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(item.isError ? Color.red : (item.kind == .reasoning ? Color.secondary : Brand.cyan))
                        .frame(width: 14)
                    Text(item.kind == .reasoning ? "Размышление" : (item.toolName.isEmpty ? "Инструмент" : item.toolName))
                        .font(.system(size: 12 * fontScale, weight: .medium))
                        .foregroundStyle(.secondary)
                    if item.kind == .tool, !item.toolPreview.isEmpty {
                        Text(item.toolPreview)
                            .font(.system(size: 11.5 * fontScale))
                            .foregroundStyle(Color.secondary.opacity(0.8))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: expanded.contains(item.id) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Color.secondary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded.contains(item.id) {
                let bodyText = item.kind == .reasoning ? item.text : (item.output.isEmpty ? item.inputText : item.output)
                if !bodyText.isEmpty {
                    ScrollView(.vertical) {
                        Text(bodyText)
                            .font(.system(size: 11 * fontScale, design: item.kind == .tool ? .monospaced : .default))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 210)
                    .background(Brand.codeBg)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .padding(.leading, 18)
                }
            }
        }
    }
}

struct ChatItemRow: View {
    let item: ChatItem
    var sessionId: String = ""
    var api: APIClient? = nil
    var workspaceRoot: String = ""
    var onUserAction: ((String, ChatItem) -> Void)? = nil

    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    @AppStorage("chdv.themePreset") private var themePreset = "web"
    @AppStorage("chdv.bubbleHex") private var bubbleHex = ""
    @State private var showDiffSheet = false

    private var bubbleColor: Color { Color(hex: ThemeManager.bubbleHex(preset: themePreset, override: bubbleHex)) }
    private var bubbleInk: Color { ThemeManager.readableText(on: ThemeManager.bubbleHex(preset: themePreset, override: bubbleHex)) }

    private var editOld: String { item.inputDict.s("old_string", default: item.inputDict.s("old_text")) }
    private var editNew: String { item.inputDict.s("new_string", default: item.inputDict.s("new_text")) }

    var body: some View {
        switch item.kind {
        case .user:
            HStack {
                Spacer(minLength: 28)
                VStack(alignment: .trailing, spacing: 4) {
                    VStack(alignment: .leading, spacing: 6) {
                        if !item.attachments.isEmpty, let api {
                            BubbleAttachmentsView(attachments: item.attachments, localImages: item.localImages,
                                                  sessionId: sessionId, api: api)
                        }
                        if !item.text.isEmpty {
                            Text(item.text)
                                .font(.system(size: 16 * fontScale))
                                .foregroundStyle(bubbleInk)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(bubbleColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .contextMenu {
                        Button { onUserAction?("copy", item) } label: { Label("Копировать", systemImage: "doc.on.doc") }
                        Button { onUserAction?("edit", item) } label: { Label("Редактировать…", systemImage: "pencil") }
                        Button { onUserAction?("retry", item) } label: { Label("Повторить запрос", systemImage: "arrow.clockwise") }
                        Button { onUserAction?("fork", item) } label: { Label("Ответвить отсюда (Fork)", systemImage: "arrow.triangle.branch") }
                        Button(role: .destructive) { onUserAction?("undo", item) } label: { Label("Откатить этот ход (undo)", systemImage: "arrow.uturn.backward.circle") }
                    }
                    if let d = item.createdAt {
                        Text(TimeText.clock(d))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 4)
                    }
                }
            }
        case .assistant:
            AssistantAnswerRow(text: item.text, time: item.createdAt.map { TimeText.clock($0) })
        case .reasoning:
            Text(item.text)
                .font(.system(size: 11.5 * fontScale))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        case .tool:
            VStack(alignment: .leading, spacing: 4) {
                Text("\(item.toolName) · \(item.toolPreview)")
                    .font(.system(size: 12 * fontScale))
                    .foregroundStyle(.secondary)
                if !editOld.isEmpty || !editNew.isEmpty {
                    Button { showDiffSheet = true } label: {
                        Label("Diff", systemImage: "plus.forwardslash.minus").font(.caption2).foregroundStyle(Brand.mint)
                    }.buttonStyle(.plain)
                }
            }
            .sheet(isPresented: $showDiffSheet) {
                SimpleDiffSheet(title: item.toolName, oldText: editOld, newText: editNew)
            }
        case .notice:
            Text(item.text)
                .font(.caption2)
                .foregroundStyle(item.isError ? Color.red.opacity(0.9) : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
                .padding(.vertical, 4)
        }
    }
}

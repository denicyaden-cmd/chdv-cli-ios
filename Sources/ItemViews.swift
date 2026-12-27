import SwiftUI

struct ChatItemRow: View {
    let item: ChatItem
    var sessionId: String = ""
    var api: APIClient? = nil
    var workspaceRoot: String = ""
    var onUserAction: ((String, ChatItem) -> Void)? = nil

    @State private var reasoningOpen = false
    @State private var toolOpen = false
    @State private var showDiffSheet = false
    @State private var showToolFile = false

    private var editOld: String { item.inputDict.s("old_string", default: item.inputDict.s("old_text")) }
    private var editNew: String { item.inputDict.s("new_string", default: item.inputDict.s("new_text")) }
    private var toolFilePath: String { item.inputDict.s("file_path", default: item.inputDict.s("path")) }

    var body: some View {
        switch item.kind {
        case .user:
            HStack {
                Spacer(minLength: 28)
                VStack(alignment: .leading, spacing: 6) {
                    if !item.attachments.isEmpty, let api {
                        BubbleAttachmentsView(attachments: item.attachments, localImages: item.localImages,
                                              sessionId: sessionId, api: api)
                    }
                    if !item.text.isEmpty {
                        Text(item.text)
                            .font(.body)
                            .foregroundStyle(Color(hex: "04101F"))
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(Brand.mint.opacity(0.92))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .contextMenu {
                    Button { onUserAction?("copy", item) } label: { Label("Копировать", systemImage: "doc.on.doc") }
                    Button { onUserAction?("edit", item) } label: { Label("Редактировать…", systemImage: "pencil") }
                    Button { onUserAction?("retry", item) } label: { Label("Повторить запрос", systemImage: "arrow.clockwise") }
                    Button(role: .destructive) { onUserAction?("undo", item) } label: { Label("Откатить этот ход (undo)", systemImage: "arrow.uturn.backward.circle") }
                }
            }
        case .assistant:
            AssistantAnswerRow(text: item.text)
        case .reasoning:
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { reasoningOpen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "lightbulb")
                        Text(item.isRunning ? tr("Думает…", "Thinking…") : tr("Размышление", "Reasoning"))
                            .font(.caption.weight(.medium))
                        if item.isRunning { ProgressView().scaleEffect(0.6) }
                        Spacer()
                        Image(systemName: reasoningOpen ? "chevron.up" : "chevron.right")
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                if reasoningOpen && !item.text.isEmpty {
                    Text(item.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.leading, 4)
        case .tool:
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { toolOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.isError ? "xmark.circle.fill" : (item.isRunning ? "gearshape.2" : "terminal"))
                            .font(.caption)
                            .foregroundStyle(item.isError ? Color.red : Brand.cyan)
                        Text(item.toolName.isEmpty ? "Инструмент" : item.toolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(item.toolPreview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if item.isRunning { ProgressView().scaleEffect(0.6) }
                        Image(systemName: toolOpen ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !editOld.isEmpty || !editNew.isEmpty {
                    Button {
                        showDiffSheet = true
                    } label: {
                        Label("Изменения файла (diff)", systemImage: "plus.forwardslash.minus")
                            .font(.caption2.weight(.medium)).foregroundStyle(Brand.mint)
                            .padding(.horizontal, 10).padding(.bottom, 4)
                    }
                    .buttonStyle(.plain)
                }
                if !toolFilePath.isEmpty, api != nil {
                    Button {
                        showToolFile = true
                    } label: {
                        Label("Открыть файл из вызова", systemImage: "doc.text.magnifyingglass")
                            .font(.caption2).foregroundStyle(Brand.cyan)
                            .padding(.horizontal, 10).padding(.bottom, 4)
                    }
                    .buttonStyle(.plain)
                }

                if toolOpen {
                    if !item.inputText.isEmpty {
                        Text(item.inputText)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(.horizontal, 10)
                            .padding(.top, 4)
                    }
                    if !item.output.isEmpty {
                        CodeBlockView(code: String(item.output.prefix(8000)))
                            .padding(.horizontal, 8)
                            .padding(.bottom, 6)
                    } else if item.toolPreview.isEmpty {
                        Text(item.status == "running" ? "Выполняется…" : "Нет вывода")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 8)
                            .padding(.horizontal, 10)
                    }
                }
            }
            .background(Color.secondary.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .sheet(isPresented: $showDiffSheet) {
                SimpleDiffSheet(title: item.toolName, oldText: editOld, newText: editNew)
            }
            .sheet(isPresented: $showToolFile) {
                if let api {
                    NavigationStack {
                        FileContentView(api: api, sessionId: sessionId, workspaceRoot: workspaceRoot, relPath: toolFilePath)
                    }
                }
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

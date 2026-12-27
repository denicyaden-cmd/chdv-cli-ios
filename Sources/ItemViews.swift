import SwiftUI
import UIKit

struct CodeBlockView: View {
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Скопировано" : "Копировать", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(copied ? Brand.mint : Color.secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color(hex: "DCEBFF"))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .background(Brand.codeBg)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Brand.border, lineWidth: 1))
    }
}

struct MarkdownTextView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(MarkdownBlocks.split(text)) { block in
                if block.isCode {
                    CodeBlockView(code: block.text)
                } else {
                    Text(MarkdownBlocks.inline(block.text))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .tint(Brand.cyan)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ChatItemRow: View {
    let item: ChatItem
    @State private var reasoningOpen = false
    @State private var toolOpen = false

    var body: some View {
        switch item.kind {
        case .user:
            HStack {
                Spacer(minLength: 36)
                Text(item.text)
                    .font(.body)
                    .foregroundStyle(Color(hex: "04101F"))
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(Brand.mint.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        case .assistant:
            HStack(alignment: .top) {
                MarkdownTextView(text: item.text)
                Spacer(minLength: 8)
            }
            .padding(.vertical, 2)
        case .reasoning:
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { reasoningOpen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "lightbulb")
                        Text(item.isRunning ? "Думает…" : "Размышление")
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
                        if item.isRunning {
                            ProgressView().scaleEffect(0.6)
                        }
                        Image(systemName: toolOpen ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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

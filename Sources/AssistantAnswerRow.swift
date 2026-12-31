import SwiftUI
import UIKit

struct AssistantAnswerRow: View {
    let text: String
    var time: String? = nil
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                MarkdownTextView(text: text)
                Spacer(minLength: 8)
            }
            HStack {
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Скопировано" : "Копировать ответ", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                        .foregroundStyle(copied ? Brand.mint : Color.secondary)
                }
                .buttonStyle(.plain)
                Spacer()
                if let time, !time.isEmpty {
                    Text(time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

import SwiftUI

struct ApprovalCardView: View {
    let item: InteractionVM
    let onDecision: (String, Bool) -> Void
    @State private var sending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(Brand.mint)
                Text("Нужно разрешение")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(item.toolName)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Brand.accent.opacity(0.2))
                    .clipShape(Capsule())
            }
            if !item.action.isEmpty {
                Text(item.action)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !item.displayText.isEmpty {
                ScrollView {
                    Text(item.displayText)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 150)
                .background(Color.black.opacity(0.25))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 8) {
                Button {
                    sending = true
                    onDecision("rejected", false)
                } label: {
                    Text("Отклонить")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.red.opacity(0.16))
                        .foregroundStyle(Color.red)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(sending)

                Button {
                    sending = true
                    onDecision("approved", false)
                } label: {
                    Text("Разрешить")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Brand.mint)
                        .foregroundStyle(Brand.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(sending)
            }
            Button {
                sending = true
                onDecision("approved", true)
            } label: {
                Text("Разрешить для всей сессии")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Brand.mint)
            }
            .buttonStyle(.plain)
            .disabled(sending)
        }
        .padding(12)
        .background(Brand.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.mint.opacity(0.45), lineWidth: 1))
        .opacity(sending ? 0.6 : 1)
    }
}

struct QuestionCardView: View {
    let item: InteractionVM
    let onSubmit: ([String: Any], Bool) -> Void

    @State private var singleChoice: [String: String] = [:]
    @State private var multiChoice: [String: Set<String>] = [:]
    @State private var otherText: [String: String] = [:]
    @State private var sending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "questionmark.circle.fill").foregroundStyle(Brand.cyan)
                Text("Вопрос от агента").font(.subheadline.weight(.bold))
                Spacer()
            }
            ForEach(Array(item.questions.enumerated()), id: \.offset) { _, q in
                let qid = q.s("id")
                VStack(alignment: .leading, spacing: 7) {
                    Text(q.s("question"))
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    let opts = q.arr("options")
                    let multi = q.b("multi_select")
                    ForEach(Array(opts.enumerated()), id: \.offset) { _, opt in
                        let oid = opt.s("id")
                        Button {
                            if multi {
                                var set = multiChoice[qid] ?? []
                                if set.contains(oid) { set.remove(oid) } else { set.insert(oid) }
                                multiChoice[qid] = set
                            } else {
                                singleChoice[qid] = oid
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected(qid: qid, oid: oid, multi: multi) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected(qid: qid, oid: oid, multi: multi) ? Brand.mint : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.s("label"))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if !opt.s("description").isEmpty {
                                        Text(opt.s("description"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                    if q.b("allow_other") {
                        TextField(q.s("other_label", default: "Свой вариант"), text: Binding(
                            get: { otherText[qid] ?? "" },
                            set: { otherText[qid] = $0 }
                        ))
                        .font(.caption)
                        .padding(8)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            HStack {
                Button {
                    sending = true
                    onSubmit([:], true)
                } label: {
                    Text("Пропустить").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    sending = true
                    onSubmit(buildAnswers(), false)
                } label: {
                    Text("Ответить")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Brand.mint)
                        .foregroundStyle(Brand.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(sending)
            }
        }
        .padding(12)
        .background(Brand.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.cyan.opacity(0.4), lineWidth: 1))
        .opacity(sending ? 0.6 : 1)
    }

    private func isSelected(qid: String, oid: String, multi: Bool) -> Bool {
        if multi { return (multiChoice[qid] ?? []).contains(oid) }
        return singleChoice[qid] == oid
    }

    private func buildAnswers() -> [String: Any] {
        var out: [String: Any] = [:]
        for q in item.questions {
            let qid = q.s("id")
            let multi = q.b("multi_select")
            let custom = (otherText[qid] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                out[qid] = ["kind": "other", "text": custom]
            } else if multi {
                let ids = Array(multiChoice[qid] ?? []).sorted()
                if ids.isEmpty { out[qid] = ["kind": "skipped"] }
                else { out[qid] = ["kind": "multi", "option_ids": ids] }
            } else if let sel = singleChoice[qid], !sel.isEmpty {
                out[qid] = ["kind": "single", "option_id": sel]
            } else {
                out[qid] = ["kind": "skipped"]
            }
        }
        return out
    }
}

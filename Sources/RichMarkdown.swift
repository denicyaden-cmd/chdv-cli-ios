import SwiftUI
import UIKit

enum MarkdownBlock {
    case code(lang: String, text: String)
    case heading(level: Int, text: String)
    case table(headers: [String], rows: [[String]])
    case image(url: String)
    case paragraph(String)
}

private final class MarkdownBlocksBox { let blocks: [MarkdownBlock]; init(_ b: [MarkdownBlock]) { self.blocks = b } }

enum RichMarkdownParser {
    private static let parseCache = NSCache<NSString, MarkdownBlocksBox>()
    private static let codeCache = NSCache<NSString, NSAttributedString>()
    static func parse(_ text: String) -> [MarkdownBlock] {
        if let c = parseCache.object(forKey: text as NSString)?.blocks { return c }
        let lines = text.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0
        var paragraph: [String] = []

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { blocks.append(.paragraph(joined)) }
            paragraph = []
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushParagraph()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }
                blocks.append(.code(lang: lang, text: codeLines.joined(separator: "\n")))
                continue
            }

            if trimmed.hasPrefix("#"), isHeading(trimmed) {
                flushParagraph()
                let hashes = trimmed.prefix { $0 == "#" }.count
                let title = String(trimmed.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(level: min(6, max(1, hashes)), text: title))
                i += 1
                continue
            }

            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                flushParagraph()
                let headers = parseRow(trimmed)
                var rows: [[String]] = []
                i += 2
                while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(parseRow(lines[i]))
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            if let imgUrl = standaloneImageUrl(trimmed) {
                flushParagraph()
                blocks.append(.image(url: imgUrl))
                i += 1
                continue
            }

            paragraph.append(line)
            i += 1
        }
        flushParagraph()
        parseCache.setObject(MarkdownBlocksBox(blocks), forKey: text as NSString)
        return blocks
    }

    private static func isHeading(_ s: String) -> Bool {
        let hashes = s.prefix { $0 == "#" }.count
        guard hashes >= 1, hashes <= 6, s.count > hashes else { return false }
        return s[s.index(s.startIndex, offsetBy: hashes)] == " "
    }

    private static func isTableSeparator(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.contains("|") else { return false }
        return t.replacingOccurrences(of: "|", with: "").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: " ", with: "").isEmpty
    }

    private static func parseRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func standaloneImageUrl(_ s: String) -> String? {
        guard s.hasPrefix("!["), let close = s.range(of: "]("), s.hasSuffix(")") else { return nil }
        return String(s[close.upperBound..<s.index(before: s.endIndex)])
    }

    static func inlineAttributed(_ text: String) -> AttributedString {
        guard let base = try? NSAttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        let mutable = NSMutableAttributedString(attributedString: base)
        let a = AttributedString(base)
        for run in a.runs {
            let nsr = NSRange(run.range, in: a)
            guard nsr.length > 0, NSMaxRange(nsr) <= mutable.length else { continue }
            if run.inlinePresentationIntent?.contains(.code) == true {
                mutable.addAttribute(.backgroundColor, value: UIColor.secondarySystemFill, range: nsr)
                mutable.addAttribute(.foregroundColor, value: UIColor.label, range: nsr)
            } else if run.link != nil {
                mutable.addAttribute(.foregroundColor, value: UIColor(red: 0.0, green: 0.82, blue: 0.98, alpha: 1), range: nsr)
            }
        }
        return AttributedString(mutable)
    }

    private static let keywords: Set<String> = [
        "import","from","as","let","var","const","func","function","def","class","struct","enum","extension",
        "return","if","else","guard","for","in","while","switch","case","default","break","continue","do","catch",
        "try","await","async","throw","throws","public","private","internal","static","final","override","init",
        "new","self","this","super","nil","null","true","false","None","True","False","and","or","not","is","with",
        "lambda","yield","export","package","interface","type","protocol","where","when","then","fi","done","esac"
    ]

    static func highlighted(_ code: String, language: String, fontSize: CGFloat = 13, fontChoice: String = "mono") -> AttributedString {
        let key = "\(fontSize)|\(fontChoice)|\(code)" as NSString
        if let cached = codeCache.object(forKey: key) { return AttributedString(cached) }
        let baseFont: UIFont
        if fontChoice == "menlo" { baseFont = UIFont(name: "Menlo", size: fontSize) ?? UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }
        else if fontChoice == "courier" { baseFont = UIFont(name: "Courier", size: fontSize) ?? UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }
        else { baseFont = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }
        let base = NSMutableAttributedString(string: code, attributes: [
            .foregroundColor: UIColor(red: 0.86, green: 0.92, blue: 1.0, alpha: 1.0),
            .font: baseFont
        ])
        guard code.count <= 12000 else { return AttributedString(base) }
        let full = NSRange(location: 0, length: base.length)
        let patterns: [(String, UIColor)] = [
            ("(//[^\\n]*|#\\s*[^\\n]*|--[^\\n]*)", UIColor(red: 0.48, green: 0.62, blue: 0.55, alpha: 1)),
            ("(\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*')", UIColor(red: 1.0, green: 0.72, blue: 0.46, alpha: 1)),
            ("\\b\\d+(?:\\.\\d+)?\\b", UIColor(red: 0.86, green: 0.72, blue: 1.0, alpha: 1))
        ]
        for (pat, color) in patterns {
            if let re = try? NSRegularExpression(pattern: pat) {
                for m in re.matches(in: code, range: full) {
                    base.addAttribute(.foregroundColor, value: color, range: m.range)
                }
            }
        }
        if let wordRe = try? NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]*\\b") {
            for m in wordRe.matches(in: code, range: full) {
                guard let swiftRange = Range(m.range, in: code) else { continue }
                let w = String(code[swiftRange])
                if keywords.contains(w) {
                    base.addAttribute(.foregroundColor, value: UIColor(red: 0.35, green: 0.9, blue: 0.85, alpha: 1), range: m.range)
                }
            }
        }
        codeCache.setObject(NSAttributedString(attributedString: base), forKey: key)
        return AttributedString(base)
    }
}

struct CodeBlockView: View {
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    @AppStorage("chdv.codeFont") private var codeFont = "mono"
    let code: String
    var language: String = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Brand.cyan)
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
            }
            .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(RichMarkdownParser.highlighted(code, language: language, fontSize: 12.5 * fontScale, fontChoice: codeFont))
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

struct MarkdownTableView: View {
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                        Text(RichMarkdownParser.inlineAttributed(h))
                            .font(.caption.weight(.bold))
                            .frame(minWidth: 70, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(Brand.mint.opacity(0.15))
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { cIdx, _ in
                            let cell = row.indices.contains(cIdx) ? row[cIdx] : ""
                            Text(RichMarkdownParser.inlineAttributed(cell))
                                .font(.system(size: 12 * fontScale))
                                .frame(minWidth: 70, alignment: .leading)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                        }
                    }
                    .background(rIdx.isMultiple(of: 2) ? Color.secondary.opacity(0.06) : Color.clear)
                    Divider()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Brand.border, lineWidth: 1))
        }
    }
}

struct MarkdownTextView: View {
    @AppStorage("chdv.fontScale") private var fontScale: Double = 1.0
    @AppStorage("chdv.transcriptFont") private var transcriptFont = "default"

    private var paraDesign: Font.Design {
        switch transcriptFont {
        case "serif": return .serif
        case "rounded": return .rounded
        case "mono": return .monospaced
        default: return .default
        }
    }
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(RichMarkdownParser.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .code(let lang, let body):
                    CodeBlockView(code: body, language: lang)
                case .heading(let level, let t):
                    Text(RichMarkdownParser.inlineAttributed(t))
                        .font(.system(size: (level <= 1 ? 21 : (level == 2 ? 18 : 16)) * fontScale, weight: .bold))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .padding(.top, level <= 2 ? 4 : 1)
                case .table(let h, let r):
                    MarkdownTableView(headers: h, rows: r)
                case .image(let url):
                    if let u = URL(string: url), u.scheme?.hasPrefix("http") == true {
                        AsyncImage(url: u) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFit().frame(maxWidth: 300, maxHeight: 300)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            } else {
                                Link("Изображение по ссылке", destination: u).font(.caption)
                            }
                        }
                    } else {
                        Text(url).font(.caption2).foregroundStyle(.secondary)
                    }
                case .paragraph(let t):
                    Text(RichMarkdownParser.inlineAttributed(t))
                        .font(.system(size: 16 * fontScale, weight: .regular, design: paraDesign))
                        .foregroundStyle(.primary)
                        .lineSpacing(5.5)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

import SwiftUI

extension Color {
    init(hex: String) {
        let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        let scanner = Scanner(string: clean)
        guard scanner.scanHexInt64(&value), clean.count == 6 else {
            self.init(red: 0.8, green: 0.8, blue: 0.8)
            return
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

enum Brand {
    static let cyan = Color(hex: "00D8FE")
    static let mint = Color(hex: "00E9A5")
    static let accent = Color(hex: "00C896")
    static let ink = Color(hex: "04101F")
    static let navy = Color(hex: "0A1E3A")
    static let card = Color(hex: "0D1E35")
    static let codeBg = Color(hex: "081627")
    static let border = Color.white.opacity(0.10)
}

extension Dictionary where Key == String, Value == Any {
    func s(_ key: String, default def: String = "") -> String {
        if let v = self[key] as? String { return v }
        if let n = self[key] as? NSNumber { return n.stringValue }
        return def
    }
    func i(_ key: String) -> Int? {
        if let v = self[key] as? Int { return v }
        if let n = self[key] as? NSNumber { return n.intValue }
        if let s = self[key] as? String { return Int(s) }
        return nil
    }
    func b(_ key: String) -> Bool {
        if let v = self[key] as? Bool { return v }
        if let n = self[key] as? NSNumber { return n.boolValue }
        return false
    }
    func dict(_ key: String) -> [String: Any] {
        self[key] as? [String: Any] ?? [:]
    }
    func arr(_ key: String) -> [[String: Any]] {
        self[key] as? [[String: Any]] ?? []
    }
}

enum TimeText {
    static func fromISO(_ iso: String) -> String {
        guard !iso.isEmpty else { return "" }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        guard let d = withFrac.date(from: iso) ?? plain.date(from: iso) else { return "" }
        let sec = max(0, Int(Date().timeIntervalSince(d)))
        if sec < 60 { return "только что" }
        if sec < 3600 { return "\(sec / 60) мин назад" }
        if sec < 86400 { return "\(sec / 3600) ч назад" }
        if sec < 86400 * 7 { return "\(sec / 86400) дн назад" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "d MMM"
        return df.string(from: d)
    }
}

enum MarkdownBlocks {
    struct Block: Identifiable {
        let id = UUID()
        let isCode: Bool
        let text: String
    }

    static func split(_ raw: String) -> [Block] {
        let parts = raw.components(separatedBy: "```")
        if parts.count == 1 { return [Block(isCode: false, text: raw)] }
        var out: [Block] = []
        for (idx, part) in parts.enumerated() {
            if idx % 2 == 0 {
                if !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    out.append(Block(isCode: false, text: part))
                }
            } else {
                var body = part
                if let nl = body.firstIndex(of: "\n") {
                    let firstLine = String(body[..<nl]).trimmingCharacters(in: .whitespaces)
                    let looksLikeLang = !firstLine.isEmpty && firstLine.count <= 24 && !firstLine.contains(" ")
                    if looksLikeLang {
                        body = String(body[body.index(after: nl)...])
                    }
                }
                out.append(Block(isCode: true, text: body.trimmingCharacters(in: .newlines)))
            }
        }
        return out
    }

    static func inline(_ text: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let a = try? AttributedString(markdown: text, options: opts) { return a }
        return AttributedString(text)
    }
}

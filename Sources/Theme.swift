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

struct ThemePalette {
    let id: String
    let name: String
    let bg: String
    let card: String
    let accent: String
    let accent2: String
    let bubble: String
    let codeBg: String
}

enum ThemePresets {
    static let all: [ThemePalette] = [
        ThemePalette(id: "web", name: "Как в вебе", bg: "161616", card: "232323", accent: "1A8CFF", accent2: "4CC3FF", bubble: "2D2D32", codeBg: "1C1C1F"),
        ThemePalette(id: "chdv", name: "Моя айдентика (ChDV зелёная)", bg: "071B17", card: "0E2A24", accent: "00E9A5", accent2: "00D8FE", bubble: "00D699", codeBg: "08221D"),
        ThemePalette(id: "claude", name: "Claude Code (терракота)", bg: "1C1815", card: "2A231E", accent: "D97757", accent2: "E8926F", bubble: "5C3C2E", codeBg: "241E19"),
        ThemePalette(id: "deepseek", name: "DeepSeek (синий)", bg: "0D152B", card: "172341", accent: "4D6BFE", accent2: "7C9BFF", bubble: "4D6BFE", codeBg: "101B36"),
        ThemePalette(id: "ocean", name: "Сине-голубая", bg: "081B2C", card: "102B44", accent: "38BDF8", accent2: "67E8F9", bubble: "29B6F6", codeBg: "0B2136"),
    ]

    static func find(_ id: String) -> ThemePalette {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

enum ThemeManager {
    static func bubbleHex(preset: String, override: String) -> String {
        override.isEmpty ? ThemePresets.find(preset).bubble : override
    }

    static func isLightHex(_ hex: String) -> Bool {
        let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF), g = Double((value >> 8) & 0xFF), b = Double(value & 0xFF)
        let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        return lum > 0.53
    }

    static func readableText(on hex: String) -> Color {
        isLightHex(hex) ? Color(hex: "07131A") : Color(white: 0.97)
    }
}

extension UIColor {
    func toHexString() -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

enum Brand {
    static var palette: ThemePalette { ThemePresets.find(UserDefaults.standard.string(forKey: "chdv.themePreset") ?? "web") }
    static var cyan: Color { Color(hex: palette.accent2) }
    static var mint: Color { Color(hex: palette.accent) }
    static var accent: Color { Color(hex: palette.accent) }
    static let ink = Color(hex: "04101F")
    static let navy = Color(hex: "0A1E3A")
    static var card: Color { Color(hex: palette.card) }
    static var codeBg: Color { Color(hex: palette.codeBg) }
    static let border = Color.white.opacity(0.10)
    static let statusRunning = Color(hex: "1A8CFF")
    static let statusUnread = Color(hex: "34C759")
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
    static func parseISO(_ iso: String) -> Date? {
        guard !iso.isEmpty else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return withFrac.date(from: iso) ?? plain.date(from: iso)
    }

    static func clock(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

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

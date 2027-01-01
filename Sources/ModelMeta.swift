import Foundation
import SwiftUI

struct ModelVendorMeta {
    let company: String
    let icon: String
    let color: String
}

struct ModelRateMeta {
    let input: Double
    let output: Double
    let cacheRead: Double
    let cacheWrite: Double
}

struct ModelAidostupMeta {
    let company: String
    let mult: Double?
    let rates: ModelRateMeta?
    let tierName: String
    let ctx: Int
    let out: Int
}

enum ModelMetaStore {
    private static var companies: [String: ModelVendorMeta] = [:]
    private static var models: [String: ModelAidostupMeta] = [:]
    private static var fallback: [String: ModelAidostupMeta] = [:]
    private static var loaded = false

    private static func parseEntry(_ d: [String: Any]) -> ModelAidostupMeta {
        var rates: ModelRateMeta?
        if let r = d["rates"] as? [String: Any] {
            rates = ModelRateMeta(
                input: (r["input"] as? NSNumber)?.doubleValue ?? 0,
                output: (r["output"] as? NSNumber)?.doubleValue ?? 0,
                cacheRead: (r["cache_read"] as? NSNumber)?.doubleValue ?? 0,
                cacheWrite: (r["cache_write"] as? NSNumber)?.doubleValue ?? 0
            )
        }
        return ModelAidostupMeta(
            company: d.s("company"),
            mult: (d["mult"] as? NSNumber)?.doubleValue,
            rates: rates,
            tierName: d.s("tierName"),
            ctx: d.i("ctx") ?? 0,
            out: d.i("out") ?? 0
        )
    }

    private static func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let url = Bundle.main.url(forResource: "models_meta", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let comps = obj["companies"] as? [String: Any] ?? [:]
        for (name, raw) in comps {
            guard let d = raw as? [String: Any] else { continue }
            companies[name] = ModelVendorMeta(company: name, icon: d.s("icon"), color: d.s("color", default: "1A8CFF"))
        }
        let list = obj["models"] as? [String: Any] ?? [:]
        for (key, raw) in list {
            guard let d = raw as? [String: Any] else { continue }
            models[key] = parseEntry(d)
        }
        let fb = obj["fallback"] as? [String: Any] ?? [:]
        for (key, raw) in fb {
            guard let d = raw as? [String: Any] else { continue }
            fallback[key] = parseEntry(d)
        }
    }

    static func modelId(_ m: ModelOption) -> String {
        let alias = m.alias
        if let slash = alias.lastIndex(of: "/") {
            return String(alias[alias.index(after: slash)...])
        }
        return alias
    }

    static func meta(for m: ModelOption) -> ModelAidostupMeta? {
        loadIfNeeded()
        if let e = models[m.alias] { return e }
        return fallback[modelId(m)]
    }

    static func vendorName(for m: ModelOption) -> String {
        loadIfNeeded()
        if let c = meta(for: m)?.company, !c.isEmpty { return c }
        let s = (m.display + " " + m.alias).lowercased()
        if s.contains("claude") || s.contains("anthropic") { return "Anthropic" }
        if s.contains("gemini") || s.contains("google") { return "Google" }
        if s.contains("deepseek") { return "DeepSeek" }
        if s.contains("glm") || s.contains("z.ai") || s.contains("zhipu") { return "Zhipu AI" }
        if s.contains("grok") { return "xAI" }
        if s.contains("qwen") { return "Alibaba" }
        if s.contains("kimi") || s.contains("moonshot") { return "Moonshot AI" }
        if s.contains("hunyuan") || s.contains("tencent") { return "Tencent" }
        if s.contains("minimax") { return "MiniMax" }
        if s.contains("kling") { return "Kling" }
        if s.contains("step") { return "StepFun" }
        if s.contains("mimo") || s.contains("xiaomi") { return "Xiaomi" }
        if s.contains("nemotron") || s.contains("nvidia") { return "NVIDIA" }
        if s.contains("meta") || s.contains("muse") { return "Meta" }
        if s.contains("gpt") || s.contains("openai") || s.contains("o1") || s.contains("o3") { return "OpenAI" }
        return "Другие"
    }

    static func vendor(for m: ModelOption) -> ModelVendorMeta {
        loadIfNeeded()
        let name = vendorName(for: m)
        if let v = companies[name] { return v }
        return ModelVendorMeta(company: name, icon: "", color: "1A8CFF")
    }

    static func vendor(byName name: String) -> ModelVendorMeta {
        loadIfNeeded()
        if let v = companies[name] { return v }
        return ModelVendorMeta(company: name, icon: "", color: "1A8CFF")
    }

    static func formatMult(_ v: Double) -> String {
        if v == v.rounded() { return String(format: "%.0f", v) }
        let s = String(format: "%.3f", v)
        var trimmed = s
        while trimmed.hasSuffix("0") { trimmed.removeLast() }
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed.replacingOccurrences(of: ".", with: ",")
    }
}

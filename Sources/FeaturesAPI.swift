import Foundation
import CryptoKit

struct PromptExtras: Codable {
    var goalObjective: String = ""
    var goalControl: String = ""
    var swarmMode: Bool = false
    var agentId: String = ""
    var disabledTools: [String] = []

    static func load(sessionId: String) -> PromptExtras {
        guard let data = UserDefaults.standard.data(forKey: "chdv.extras.\(sessionId)"),
              let ex = try? JSONDecoder().decode(PromptExtras.self, from: data) else { return PromptExtras() }
        return ex
    }

    func save(sessionId: String) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "chdv.extras.\(sessionId)")
        }
    }
}

struct PromptItemInfo: Identifiable, Hashable {
    let id: String
    let status: String
    let text: String

    init(json: [String: Any]) {
        id = json.s("prompt_id")
        status = json.s("status")
        text = json.arr("content").compactMap { part -> String? in
            guard part.s("type") == "text" else { return nil }
            let t = part.s("text")
            return t.isEmpty ? nil : t
        }.joined(separator: " ")
    }
}

struct FsEntryInfo: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    let isDir: Bool
    let size: Int
    let isBinary: Bool
    let gitStatus: String

    init(json: [String: Any]) {
        path = json.s("path")
        name = json.s("name", default: json.s("path"))
        isDir = json.b("is_directory") || json.s("kind") == "dir" || json.s("kind") == "directory"
        size = json.i("size") ?? 0
        isBinary = json.b("is_binary")
        gitStatus = json.s("git_status")
    }
}

struct FileChangeInfo: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let status: String
    let additions: Int
    let deletions: Int

    init(json: [String: Any]) {
        path = json.s("path")
        status = json.s("status")
        additions = json.i("additions") ?? 0
        deletions = json.i("deletions") ?? 0
    }
}

struct SkillInfo: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let description: String
}

struct ToolInfo: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let description: String
    let active: Bool
}

extension APIClient {
    private func encoded(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    func promptQueue(sessionId: String) async throws -> (active: PromptItemInfo?, queued: [PromptItemInfo]) {
        let d = try await request(path: "/sessions/\(sessionId)/prompts", timeout: 25)
        let active = (d["active"] as? [String: Any]).map { PromptItemInfo(json: $0) }
        let queued = d.arr("queued").map { PromptItemInfo(json: $0) }.filter { !$0.id.isEmpty }
        return (active, queued)
    }

    func steerQueuedPrompts(sessionId: String, ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        _ = try await request(path: "/sessions/\(sessionId)/prompts::steer", method: "POST", body: ["prompt_ids": ids], timeout: 30)
    }

    func abortPromptById(sessionId: String, promptId: String) async throws {
        _ = try await request(path: "/sessions/\(sessionId)/prompts/\(encoded(promptId)):abort", method: "POST", body: [:], timeout: 30)
    }

    @discardableResult
    func sessionActionData(sessionId: String, action: String, body: [String: Any] = [:]) async throws -> [String: Any] {
        try await request(path: "/sessions/\(sessionId):\(action)", method: "POST", body: body, timeout: 90)
    }

    func deleteSession(sessionId: String) async throws {
        _ = try await sessionActionData(sessionId: sessionId, action: "delete")
    }

    func undoTurn(sessionId: String, turnId: String) async throws {
        _ = try await sessionActionData(sessionId: sessionId, action: "undo", body: ["turn_id": turnId])
    }

    func forkSession(sessionId: String) async throws -> String {
        let d = try await sessionActionData(sessionId: sessionId, action: "fork", body: [:])
        return d.s("id")
    }

    func fsList(sessionId: String, path: String, depth: Int = 1) async throws -> [FsEntryInfo] {
        let d = try await request(path: "/sessions/\(sessionId)/fs:list", method: "POST", body: [
            "path": path, "depth": depth, "limit": 300, "show_hidden": true, "follow_gitignore": false
        ], timeout: 40)
        return d.arr("items").map { FsEntryInfo(json: $0) }.filter { !$0.path.isEmpty }
    }

    func fsRead(sessionId: String, path: String) async throws -> (content: String, truncated: Bool, mime: String) {
        let d = try await request(path: "/sessions/\(sessionId)/fs:read", method: "POST", body: ["path": path, "length": 3000000], timeout: 60)
        return (d.s("content"), d.b("truncated"), d.s("mime"))
    }

    func saveWorkspaceFile(path: String, content: String, originalContent: String?, isNew: Bool) async throws {
        let revision: String
        if isNew {
            revision = "missing"
        } else {
            let digest = SHA256.hash(data: Data((originalContent ?? content).utf8))
            revision = digest.map { String(format: "%02x", $0) }.joined()
        }
        let qPath = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? path
        _ = try await putPlainText(pathWithQuery: "/fs::content?path=\(qPath)&revision=\(revision)", body: content)
    }

    func workspaceFileDownload(sessionId: String, relativePath: String) async throws -> (Data, String) {
        let clean = relativePath.drop(while: { $0 == "/" })
        return try await downloadData(path: "/sessions/\(sessionId)/fs/\(clean):download")
    }

    func fileChanges(sessionId: String, turnNumber: Int) async throws -> (changes: [FileChangeInfo], recorded: Bool) {
        let d = try await request(path: "/sessions/\(sessionId)/file-history/changes?turn_number=\(turnNumber)", timeout: 45)
        return (d.arr("changes").map { FileChangeInfo(json: $0) }, d.b("recorded"))
    }

    func fileContentAt(sessionId: String, turnNumber: Int, path: String, phase: String) async throws -> String {
        let p = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? path
        let d = try await request(path: "/sessions/\(sessionId)/file-history/content?turn_number=\(turnNumber)&path=\(p)&phase=\(phase)", timeout: 45)
        return (d["content"] as? [String: Any])?.s("content") ?? ""
    }

    func skills(sessionId: String) async throws -> [SkillInfo] {
        let d = try await request(path: "/sessions/\(sessionId)/skills", timeout: 25)
        return d.arr("skills").compactMap { s in
            let name = s.s("name")
            return name.isEmpty ? nil : SkillInfo(name: name, description: s.s("description"))
        }.sorted { $0.name < $1.name }
    }

    func activateSkill(sessionId: String, name: String, args: String) async throws {
        let body: [String: Any] = ["args": args, "metadata": ["client": "chdv-ios"]]
        _ = try await request(path: "/sessions/\(sessionId)/skills/\(encoded(name)):activate", method: "POST", body: body, timeout: 60)
    }

    func tools(sessionId: String) async throws -> [ToolInfo] {
        let q = sessionId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? sessionId
        let d = try await request(path: "/tools?session_id=\(q)", timeout: 30)
        return d.arr("tools").map { ToolInfo(name: $0.s("name"), description: $0.s("description"), active: $0["active"] as? Bool ?? true) }
            .sorted { $0.name < $1.name }
    }

    func gitInfo(sessionId: String, diff: Bool) async throws -> String {
        let action = diff ? "diff" : "git_status"
        let d = try await request(path: "/sessions/\(sessionId)/fs:\(action)", method: "POST", body: ["path": "."], timeout: 60)
        for key in ["diff", "patch", "content", "output", "raw"] {
            let v = d.s(key)
            if !v.isEmpty { return v }
        }
        if let raw = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted]), let str = String(data: raw, encoding: .utf8) {
            return str
        }
        return "Пустой ответ"
    }

    func managedUsage() async throws -> [String: Any] {
        try await request(path: "/oauth/usage", timeout: 40)
    }

    func sessionMediaData(sessionId: String, fileId: String) async throws -> (Data, String) {
        if !sessionId.isEmpty {
            if let res = try? await downloadData(path: "/sessions/\(sessionId)/media/\(fileId)") {
                return res
            }
        }
        return try await downloadData(path: "/files/\(fileId)")
    }
}

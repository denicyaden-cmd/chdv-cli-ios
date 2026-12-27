import Foundation

struct ProviderModelSpend: Identifiable, Hashable {
    var id: String { model }
    let model: String
    let tokens: Int
    let requests: Int
}

struct ProviderBalanceVM: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let balance: Int
    let spentToday: Int
    let requestsToday: Int
    let ok: Bool
    let stale: Bool
    let topModels: [ProviderModelSpend]
}

struct ProviderBalancesSummary {
    let updated: Date
    let total: Int
    let spentToday: Int
    let providers: [ProviderBalanceVM]
}

struct CIRunVM: Identifiable, Hashable {
    var id: String { name + url }
    let name: String
    let status: String
    let conclusion: String
    let url: String
}

extension APIClient {
    func wtCreate(repoRoot: String, slug: String, baseRef: String = "") async throws -> (path: String, branch: String) {
        var body: [String: Any] = ["repo_root": repoRoot, "slug": slug]
        if !baseRef.isEmpty { body["base_ref"] = baseRef }
        let d = try await toolsRequest(path: "/worktree/create", method: "POST", body: body)
        return (d.s("path"), d.s("branch"))
    }

    func branchCreate(repoRoot: String, name: String) async throws -> String {
        let d = try await toolsRequest(path: "/branch/create", method: "POST", body: ["repo_root": repoRoot, "name": name])
        return d.s("branch")
    }

    func gitCommitTools(repoRoot: String, message: String) async throws -> String {
        let d = try await toolsRequest(path: "/git/commit", method: "POST", body: ["repo_root": repoRoot, "message": message])
        return d.s("commit")
    }

    func gitPushTools(repoRoot: String) async throws -> String {
        let d = try await toolsRequest(path: "/git/push", method: "POST", body: ["repo_root": repoRoot])
        return d.s("output")
    }

    func openPRTools(repoRoot: String, title: String) async throws -> (url: String, number: Int) {
        let d = try await toolsRequest(path: "/git/open-pr", method: "POST", body: ["repo_root": repoRoot, "title": title])
        return (d.s("url"), d.i("number") ?? 0)
    }

    func ciStatusTools(repoRoot: String) async throws -> (state: String, runs: [CIRunVM]) {
        let d = try await toolsRequest(path: "/git/ci", method: "POST", body: ["repo_root": repoRoot])
        let runs = d.arr("runs").map { r in CIRunVM(name: r.s("name"), status: r.s("status"), conclusion: r.s("conclusion"), url: r.s("url")) }
        return (d.s("state", default: "none"), runs)
    }

    func createSessionExtended(workspaceRoot: String, environmentId: String = "", environmentCwd: String = "") async throws -> String {
        var body: [String: Any] = ["metadata": ["client": "chdv-ios"]]
        if !environmentId.isEmpty && environmentId != "local" {
            body["environment_id"] = environmentId
            if !environmentCwd.trimmingCharacters(in: .whitespaces).isEmpty {
                body["environment_cwd"] = environmentCwd.trimmingCharacters(in: .whitespaces)
            } else if !workspaceRoot.isEmpty {
                body["workspace_root"] = workspaceRoot
            }
        } else {
            body["workspace_root"] = workspaceRoot.isEmpty ? "/home/denya" : workspaceRoot
        }
        let d = try await request(path: "/sessions", method: "POST", body: body, timeout: 60)
        let sid = d.s("id")
        if sid.isEmpty { throw ClientError(message: "Сервер не вернул ID сессии") }
        return sid
    }

    func forkSessionAt(sessionId: String, turnIndex: Int?, title: String?) async throws -> String {
        var body: [String: Any] = [:]
        if let turnIndex, turnIndex >= 0 { body["turn_index"] = turnIndex }
        if let title, !title.isEmpty { body["title"] = title }
        let d = try await request(path: "/sessions/\(sessionId):fork", method: "POST", body: body, timeout: 90)
        return d.s("id")
    }

    func listEnvironmentsFor(sessionId: String) async throws -> [(id: String, type: String, status: String)] {
        let d = try await request(path: "/sessions/\(sessionId)/environments", timeout: 25)
        return d.arr("environments").map { (id: $0.s("environment_id"), type: $0.s("type"), status: $0.s("status")) }.filter { !$0.id.isEmpty }
    }

    func wtList(repoRoot: String) async throws -> [(path: String, branch: String, head: String)] {
        let d = try await toolsRequest(path: "/worktree/list", method: "POST", body: ["repo_root": repoRoot])
        return d.arr("items").map { ($0.s("path"), $0.s("branch"), $0.s("head")) }.filter { !$0.path.isEmpty }
    }

    func wtRemove(worktreePath: String) async throws {
        _ = try await toolsRequest(path: "/worktree/remove", method: "POST", body: ["worktree_path": worktreePath])
    }

    func providerBalances() async throws -> ProviderBalancesSummary {
        let d = try await toolsRequest(path: "/provider/balances", method: "POST", body: [:])
        let provs = d.arr("providers").map { p -> ProviderBalanceVM in
            let tops = (p["top_models"] as? [[String: Any]] ?? []).map { t in
                ProviderModelSpend(model: t.s("model"), tokens: t.i("tokens") ?? 0, requests: t.i("requests") ?? 0)
            }
            return ProviderBalanceVM(
                name: p.s("name", default: "—"),
                balance: p.i("balance") ?? 0,
                spentToday: p.i("spent_today") ?? 0,
                requestsToday: p.i("requests_today") ?? 0,
                ok: p.b("ok"),
                stale: p.b("stale"),
                topModels: tops
            )
        }
        return ProviderBalancesSummary(updated: Date(timeIntervalSince1970: TimeInterval(d.i("updated") ?? 0)), total: d.i("total") ?? 0, spentToday: d.i("spent_today") ?? 0, providers: provs)
    }
}

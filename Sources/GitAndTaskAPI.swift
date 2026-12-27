import Foundation


struct HealthDisk: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let label: String
    let totalGB: Double
    let freeGB: Double
    let usedPct: Int
}

struct HealthService: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let active: Bool
    let status: String
}

struct ServerHealthSummary {
    let load: [Double]
    let cores: Int
    let memTotalMB: Int
    let memAvailMB: Int
    let swapTotalMB: Int
    let swapFreeMB: Int
    let uptimeSec: Int
    let disks: [HealthDisk]
    let services: [HealthService]
}

struct IOSSignAppRow: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let version: String
    let build: String
    let until: String
    let daysLeft: Double
}

struct IOSSigningSummary {
    let awake: Bool
    let apps: [IOSSignAppRow]
    let autoEnabled: Bool
    let autoLastResult: String
    let autoQueue: [String]
}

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

    static func defaultEnvCwd(_ envId: String) -> String {
        if envId == "laptop" { return "/home/den-nout" }
        if envId == "vps" { return "/root" }
        return "/home/denya"
    }

    func createSessionExtended(workspaceRoot: String, environmentId: String = "", environmentCwd: String = "") async throws -> String {
        var body: [String: Any] = ["metadata": ["client": "chdv-ios"]]
        body["workspace_root"] = workspaceRoot.isEmpty ? "/home/denya" : workspaceRoot
        if !environmentId.isEmpty && environmentId != "local" {
            body["environment_id"] = environmentId
            let ec = environmentCwd.trimmingCharacters(in: .whitespaces)
            body["environment_cwd"] = ec.isEmpty ? APIClient.defaultEnvCwd(environmentId) : ec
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

    func serverHealth() async throws -> ServerHealthSummary {
        let d = try await toolsRequest(path: "/server/health", method: "POST", body: [:])
        let disks = d.arr("disks").map { HealthDisk(path: $0.s("path"), label: $0.s("label"), totalGB: ($0["total_gb"] as? NSNumber)?.doubleValue ?? 0, freeGB: ($0["free_gb"] as? NSNumber)?.doubleValue ?? 0, usedPct: $0.i("used_pct") ?? 0) }
        let svcs = d.arr("services").map { HealthService(name: $0.s("name"), active: $0.b("active"), status: $0.s("status")) }
        return ServerHealthSummary(load: (d["load"] as? [Double]) ?? (d["load"] as? [NSNumber])?.map { $0.doubleValue } ?? [],
                                   cores: d.i("cores") ?? 4,
                                   memTotalMB: d.i("mem_total_mb") ?? 0, memAvailMB: d.i("mem_avail_mb") ?? 0,
                                   swapTotalMB: d.i("swap_total_mb") ?? 0, swapFreeMB: d.i("swap_free_mb") ?? 0,
                                   uptimeSec: d.i("uptime_sec") ?? 0, disks: disks, services: svcs)
    }

    func aiGenerateImage(prompt: String, quality: String) async throws -> String {
        let d = try await toolsRequest(path: "/ai/generate", method: "POST", body: ["kind": "image", "prompt": prompt, "quality": quality])
        return d.s("id")
    }

    func aiGenerateVideo(prompt: String, model: String, duration: Int, aspect: String) async throws -> String {
        let d = try await toolsRequest(path: "/ai/generate", method: "POST", body: ["kind": "video", "prompt": prompt, "model": model, "duration": duration, "aspect": aspect])
        return d.s("id")
    }

    func uploadVoiceAudio(_ data: Data) async throws -> String {
        let d = try await postRawTools(path: "/ai/transcribe", body: data, extHeader: "m4a")
        return d.s("id")
    }

    func aiJobs() async throws -> [StudioJobVM] {
        let d = try await toolsRequest(path: "/ai/jobs", method: "POST", body: [:])
        return d.arr("jobs").map { j in
            StudioJobVM(rawId: j.s("id"), kind: j.s("kind"), status: j.s("status"), prompt: j.s("prompt"),
                        text: j.s("text"), error: j.s("error"), hasFile: j.b("has_file"), size: j.i("size") ?? 0)
        }
    }

    func downloadStudioFile(id: String, ext: String) async throws -> Data {
        try await downloadToolsFile(path: "/ai/file/\(id).\(ext)")
    }

    func aiSaveCloud(id: String, folder: String) async throws -> String {
        let d = try await toolsRequest(path: "/ai/save-cloud", method: "POST", body: ["id": id, "folder": folder])
        return d.s("cloud_path", default: folder)
    }

    func iosSigning() async throws -> IOSSigningSummary {
        let d = try await toolsRequest(path: "/ios/signing", method: "POST", body: [:])
        let apps = d.arr("apps").map { a in
            let dl: Double
            if let v = a["days_left"] as? NSNumber { dl = v.doubleValue } else { dl = -1 }
            return IOSSignAppRow(name: a.s("name"), version: a.s("version"), build: a.s("build"), until: a.s("until"), daysLeft: dl)
        }
        let au = d.dict("auto")
        return IOSSigningSummary(awake: d.b("awake"), apps: apps, autoEnabled: au.b("enabled"),
                                 autoLastResult: au.s("last_result"), autoQueue: (au["queue"] as? [String]) ?? [])
    }

    func iosAutoToggle(_ enabled: Bool) async throws {
        _ = try await toolsRequest(path: "/ios/auto-toggle", method: "POST", body: ["enabled": enabled])
    }

    func iosRefreshSign() async throws -> String {
        let d = try await toolsRequest(path: "/ios/refresh-sign", method: "POST", body: [:])
        return d.s("output", default: "Готово")
    }

    func iosInstallLatest() async throws -> String {
        let d = try await toolsRequest(path: "/ios/install-latest", method: "POST", body: [:])
        return d.s("queued", default: "поставлено в очередь")
    }
}

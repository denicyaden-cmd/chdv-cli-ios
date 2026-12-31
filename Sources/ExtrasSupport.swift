import Foundation
import SwiftUI
import UIKit
import AVFoundation
import CoreText
import BackgroundTasks

enum ChatCache {
    private static var dir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let u = base.appendingPathComponent("ChDVChatCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private static func fileURL(_ name: String) -> URL {
        dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_") + ".json")
    }

    static func saveItems(_ items: [ChatItem], sessionId: String) {
        let raw: [[String: Any]] = items.prefix(400).map { it in
            var d: [String: Any] = [
                "item_id": it.id, "turn_id": it.turnId, "text": it.text, "status": it.status,
                "output": it.output, "input_text": it.inputText, "name": it.toolName,
                "error": it.isError ? "err" : ""
            ]
            if let c = it.createdAt { d["created_at"] = TimeText.iso(c) }
            switch it.kind {
            case .user: d["type"] = "user_message"
            case .assistant: d["type"] = "assistant_message"
            case .reasoning: d["type"] = "reasoning"
            case .tool:
                d["type"] = "tool_call"
                if !it.mediaRefs.isEmpty { d["media"] = it.mediaRefs.map { ["kind": $0.isImage ? "image" : "file", "file_id": $0.fileId, "name": $0.name] } }
                if !it.inputText.isEmpty { d["input"] = it.inputText }
            case .notice: d["type"] = "notification"; d["title"] = it.text; d["body"] = ""
            }
            return d
        }
        guard let data = try? JSONSerialization.data(withJSONObject: raw) else { return }
        let target = fileURL("chat-" + sessionId)
        Task.detached(priority: .utility) {
            try? data.write(to: target, options: .atomic)
        }
    }

    static func loadItems(sessionId: String) -> [ChatItem] {
        guard let data = try? Data(contentsOf: fileURL("chat-" + sessionId)),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.map { ChatItem.from(json: $0, turnId: $0.s("turn_id")) }
    }

    static func saveSessions(_ sessions: [SessionVM], key: String) {
        let raw: [[String: Any]] = sessions.map {
            ["id": $0.id, "title": $0.title, "last_prompt": $0.lastPrompt, "workspace_root": $0.workspaceRoot,
             "updated_at": $0.updatedAt, "activity": $0.activity, "archived": $0.archived,
             "pending_interaction": $0.pendingInteraction, "metadata": ["client": $0.clientTag]]
        }
        if let data = try? JSONSerialization.data(withJSONObject: raw) {
            try? data.write(to: fileURL("sessions-" + key), options: .atomic)
        }
    }

    static func loadSessions(key: String) -> [SessionVM] {
        guard let data = try? Data(contentsOf: fileURL("sessions-" + key)),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.map { SessionVM(json: $0) }
    }
}

enum ChatExporter {
    static func makeMarkdownFile(title: String, text: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName(title)).md")
        do { try text.write(to: url, atomically: true, encoding: .utf8); return url }
        catch { return nil }
    }

    static func makePDFFile(title: String, text: String) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let drawRect = CGRect(x: 42, y: 48, width: 511, height: 746)
        let full = NSAttributedString(string: "# \(title)\n\n" + text, attributes: [
            .font: UIFont.systemFont(ofSize: 12),
            .foregroundColor: UIColor.black
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(full)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let data = renderer.pdfData { ctx in
            var start = 0
            let total = full.length
            while start < total {
                ctx.beginPage()
                let path = CGPath(rect: drawRect, transform: nil)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: start, length: 0), path, nil)
                CTFrameDraw(frame, ctx.cgContext)
                let range = CTFrameGetVisibleStringRange(frame)
                let used = max(1, range.length)
                start += used
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName(title)).pdf")
        do { try data.write(to: url); return url }
        catch { return nil }
    }

    private static func safeName(_ s: String) -> String {
        let clean = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return clean.isEmpty ? "CHDV-Chat" : String(clean.prefix(40))
    }
}

enum SharePresenter {
    static func present(_ urls: [URL]) {
        DispatchQueue.main.async {
            let activity = UIActivityViewController(activityItems: urls, applicationActivities: nil)
            if let pop = activity.popoverPresentationController, let top = QuickLookPresenter.topViewController() {
                pop.sourceView = top.view
                pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 120, width: 1, height: 1)
                pop.permittedArrowDirections = .down
            }
            guard let top = QuickLookPresenter.topViewController() else { return }
            top.present(activity, animated: true)
        }
    }
}

struct ShareURLsView: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

enum BackgroundRefresh {
    static let identifier = "chdv.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let appTask = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            scheduleNext()
            let work = Task {
                let api = APIClient()
                if let act = try? await api.sessions(archived: false) {
                    ChatCache.saveSessions(act, key: "active")
                }
                appTask.setTaskCompleted(success: true)
            }
            appTask.expirationHandler = { work.cancel(); appTask.setTaskCompleted(success: false) }
        }
    }

    static func scheduleNext() {
        let req = BGAppRefreshTaskRequest(identifier: identifier)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}


extension Notification.Name {
    static let chdvSessionReadChanged = Notification.Name("chdv.sessionReadChanged")
    static let chdvSessionsRefresh = Notification.Name("chdv.sessionsRefresh")
}

enum SessionReadTracker {
    private static let prefix = "chdv.sessionSeen."
    private static let migrationKey = "chdv.sessionSeen.v182"

    static func markViewed(_ sessionId: String, at date: Date = Date()) {
        guard !sessionId.isEmpty else { return }
        let key = prefix + sessionId
        let prev = UserDefaults.standard.double(forKey: key)
        let t = date.timeIntervalSince1970
        if t > prev { UserDefaults.standard.set(t, forKey: key) }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .chdvSessionReadChanged, object: sessionId)
        }
    }

    static func seenAt(_ sessionId: String) -> Date? {
        let t = UserDefaults.standard.double(forKey: prefix + sessionId)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func isUnread(_ item: SessionVM) -> Bool {
        guard !item.isRunning, !item.hasPending, let updated = item.updatedAtDate else { return false }
        guard let seen = seenAt(item.id) else { return true }
        return updated.timeIntervalSince(seen) > 2
    }

    static func migrateIfNeeded(_ items: [SessionVM]) {
        let d = UserDefaults.standard
        guard !d.bool(forKey: migrationKey) else { return }
        let now = Date().timeIntervalSince1970
        for it in items {
            d.set(max(it.updatedAtDate?.timeIntervalSince1970 ?? 0, now), forKey: prefix + it.id)
        }
        d.set(true, forKey: migrationKey)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

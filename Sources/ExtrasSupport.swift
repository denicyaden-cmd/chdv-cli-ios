import Foundation
import SwiftUI
import UIKit
import Speech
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

struct ShareURLsView: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

@MainActor
final class DictationManager: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    @Published var errorText: String?

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))

    func toggle() {
        if isRecording { stop() } else { Task { await start() } }
    }

    func start() async {
        errorText = nil
        transcript = ""
        let speechStatus = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            errorText = "Распознавание речи не разрешено. Разрешите его в Настройках iPhone (CHDV CLI → Речь)."
            return
        }
        let micOK = await AVAudioApplication.requestRecordPermission()
        guard micOK else {
            errorText = "Микрофон не разрешён. Разрешите доступ к микрофону в Настройках iPhone."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorText = "Служба распознавания речи сейчас недоступна."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let eng = AVAudioEngine()
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            let input = eng.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in
                req.append(buf)
            }
            try eng.start()
            self.engine = eng
            self.request = req

            task = recognizer.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let r = result { self.transcript = r.bestTranscription.formattedString }
                    if let err = err, self.isRecording {
                        self.errorText = "Ошибка диктовки: \(err.localizedDescription)"
                        self.stop()
                    }
                }
            }
            isRecording = true
        } catch {
            errorText = "Не удалось включить микрофон: \(error.localizedDescription)"
            stop()
        }
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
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

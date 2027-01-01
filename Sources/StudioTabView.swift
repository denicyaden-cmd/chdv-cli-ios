import SwiftUI
import UIKit
import AVKit

struct StudioTabShareBox: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct StudioTabView: View {
    @EnvironmentObject var app: AppState
    @State private var mode = "image"
    @State private var prompt = ""
    @State private var quality = "medium"
    @State private var model = "kling-video-v3"
    @State private var duration = 5
    @State private var aspect = "16:9"
    @State private var jobs: [StudioJobVM] = []
    @State private var busy = false
    @State private var message = ""
    @State private var loadedImages: [String: UIImage] = [:]
    @State private var downloadedURLs: [String: URL] = [:]
    @State private var cloudSaved: [String: String] = [:]
    @State private var loadingImages: Set<String> = []
    @State private var players: [String: AVPlayer] = [:]
    @State private var sendTarget: StudioJobVM?
    @State private var savingCloud: Set<String> = []
    @State private var deleteTarget: StudioJobVM?
    @State private var deleting: Set<String> = []
    @FocusState private var promptFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section("AI-Студия — картинка или видео") {
                    Picker("Тип генерации", selection: $mode) {
                        Text("Картинка").tag("image")
                        Text("Видео").tag("video")
                    }.pickerStyle(.segmented)
                    TextEditor(text: $prompt).frame(minHeight: 90).focused($promptFocused).overlay(alignment: .topLeading) {
                        if prompt.isEmpty {
                            Text(mode == "image" ? "Опиши логотип, обложку или картинку…" : "Опиши сцену и движение ролика…")
                                .foregroundStyle(.secondary).padding(.top, 8).allowsHitTesting(false)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(mode == "image" ? ["Логотип", "Обложка", "Постер", "Иконка", "Фон"] : ["Ролик с логотипом", "Футаж", "Анимация сцены"], id: \.self) { p in
                                Button {
                                    prompt = prompt.isEmpty ? p : prompt + ", " + p.lowercased()
                                } label: {
                                    Text(p).font(.caption2).padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Brand.accent.opacity(0.12)).clipShape(Capsule())
                                }.buttonStyle(.plain).foregroundStyle(Brand.accent)
                            }
                        }
                    }
                    if mode == "image" {
                        Picker("Качество", selection: $quality) {
                            Text("Эконом (low)").tag("low")
                            Text("Стандарт").tag("medium")
                            Text("Высокое").tag("high")
                        }
                    } else {
                        Picker("Модель видео", selection: $model) {
                            Text("Kling v3 (качество)").tag("kling-video-v3")
                            Text("Minimax H3 (быстрее)").tag("minimax-video-h3")
                        }
                        Picker("Кадр", selection: $aspect) {
                            Text("16:9").tag("16:9")
                            Text("9:16").tag("9:16")
                            Text("1:1").tag("1:1")
                        }.pickerStyle(.segmented)
                        Stepper("Длительность: \(duration) сек", value: $duration, in: 3...15)
                    }
                    Button {
                        Task { await startGen() }
                    } label: {
                        HStack {
                            if busy { ProgressView().scaleEffect(0.8) }
                            Text(busy ? "Запускаю…" : (mode == "image" ? "Сгенерировать картинку" : "Сгенерировать видео"))
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(.white).background(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain).disabled(busy || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Задача выполняется в фоне на сервере: даже если закрыть приложение, генерация дойдёт и появится в списке ниже.")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if !message.isEmpty {
                    Section {
                        Text(message).font(.caption).foregroundStyle(message.contains("Отправлено") || message.contains("Сохранено") ? Brand.accent : .primary)
                    }
                }

                Section("История генераций (\(jobs.filter { $0.kind != "transcribe" }.count))") {
                    let shown = jobs.filter { $0.kind != "transcribe" }
                    if shown.isEmpty { Text("Пока генераций нет").font(.caption).foregroundStyle(.secondary) }
                    ForEach(shown) { j in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(j.kind == "video" ? "Видео" : "Картинка").font(.caption.weight(.semibold))
                                Text(j.status == "done" ? "· готово" : (j.status == "error" ? "· ошибка" : "· в работе…"))
                                    .font(.caption2).foregroundStyle(j.status == "error" ? Color.red : (j.status == "done" ? Brand.accent : Color.secondary))
                                Spacer()
                                if j.status == "running" { ProgressView().scaleEffect(0.7) }
                            }
                            Text(j.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                            if !j.error.isEmpty { Text(j.error).font(.caption2).foregroundStyle(.red) }

                            if j.status == "done", j.kind == "image", j.hasFile {
                                if let img = loadedImages[j.rawId] {
                                    Button { ImageViewerPresenter.present(img) } label: {
                                        Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10))
                                    }.buttonStyle(.plain)
                                } else {
                                    Button("Загрузить превью") { Task { await loadImage(j.rawId) } }.font(.caption.weight(.semibold)).tint(Brand.accent)
                                }
                            }

                            if j.status == "done", j.kind == "video", j.hasFile {
                                if let u = downloadedURLs[j.rawId] {
                                    VideoPlayer(player: playerFor(j.rawId, url: u)).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 10))
                                    Button("Поделиться / сохранить MP4") { SharePresenter.present([u]) }.font(.caption.weight(.semibold)).tint(Brand.accent)
                                } else {
                                    Button("Загрузить видео для просмотра (\(max(1, j.size / 1_000_000)) МБ)") { Task { await loadVideo(j.rawId) } }
                                        .font(.caption.weight(.semibold)).tint(Brand.accent)
                                }
                            }

                            if j.status == "done", j.hasFile {
                                HStack(spacing: 8) {
                                    Button { sendTarget = j } label: {
                                        Label("Отправить в чат…", systemImage: "paperplane.fill")
                                            .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                            .padding(.horizontal, 11).padding(.vertical, 7)
                                            .background(Brand.accent).clipShape(Capsule())
                                    }.buttonStyle(.plain)

                                    Button { Task { await saveToCloud(j.rawId) } } label: {
                                        HStack(spacing: 4) {
                                            if savingCloud.contains(j.rawId) { ProgressView().scaleEffect(0.6).frame(width: 14, height: 14) }
                                            Text(cloudSaved[j.rawId] == nil ? "В облако" : "В облаке ✓").font(.caption.weight(.semibold))
                                        }
                                    }
                                    .foregroundStyle(Brand.accent)
                                    .disabled(cloudSaved[j.rawId] != nil || savingCloud.contains(j.rawId))
                                    if j.kind == "image", downloadedURLs[j.rawId] != nil || loadedImages[j.rawId] != nil {
                                        Button("Поделиться") { shareImage(j.rawId) }.font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
                                    }
                                }
                                if let cp = cloudSaved[j.rawId] { Text(cp).font(.caption2).foregroundStyle(Brand.accent) }
                            }
                            HStack {
                                Button {
                                    deleteTarget = j
                                } label: {
                                    HStack(spacing: 4) {
                                        if deleting.contains(j.rawId) { ProgressView().scaleEffect(0.6).frame(width: 14, height: 14) }
                                        else { Image(systemName: "trash").font(.caption) }
                                        Text("Удалить").font(.caption.weight(.semibold))
                                    }
                                }
                                .foregroundStyle(.red)
                                .disabled(deleting.contains(j.rawId))
                                Spacer()
                            }
                            .padding(.top, 2)
                        }
                        .padding(.vertical, 6)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { deleteTarget = j } label: { Label("Удалить", systemImage: "trash") }
                        }
                    }
                }
            }
            .navigationTitle("AI-Студия")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(TapGesture().onEnded { promptFocused = false })
            .onChange(of: mode) { _, _ in promptFocused = false }
            .onDisappear { promptFocused = false }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { promptFocused = false }
                }
            }
            .refreshable { await refreshJobs() }
            .sheet(item: $sendTarget) { job in
                StudioChatPickerSheet(job: job) { sid, text in
                    await sendToSelected(job: job, sessionId: sid, text: text)
                }
            }
            .alert("Удалить результат?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
                Button("Удалить", role: .destructive) {
                    if let t = deleteTarget { Task { await deleteJob(t) } }
                    deleteTarget = nil
                }
                Button("Отмена", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("Запись и файл будут удалены с сервера. Копии, уже сохранённые в облако, останутся.")
            }
            .task {
                await refreshJobs()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if Task.isCancelled { break }
                    await refreshJobs()
                }
            }
        }
    }

    private func startGen() async {
        promptFocused = false
        busy = true
        message = ""
        do {
            let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if mode == "image" {
                _ = try await app.api.aiGenerateImage(prompt: p, quality: quality)
            } else {
                _ = try await app.api.aiGenerateVideo(prompt: p, model: model, duration: duration, aspect: aspect)
            }
            prompt = ""
            message = "Задача запущена на сервере — результат появится в списке ниже."
            await refreshJobs()
        } catch {
            message = "Ошибка запуска: \(error.localizedDescription)"
        }
        busy = false
    }

    private func refreshJobs() async {
        if let list = try? await app.api.aiJobs() {
            if list != jobs { jobs = list }
            for j in list where j.kind == "image" && j.status == "done" && j.hasFile {
                if loadedImages[j.rawId] == nil && !loadingImages.contains(j.rawId) {
                    loadingImages.insert(j.rawId)
                    await loadImage(j.rawId)
                    loadingImages.remove(j.rawId)
                }
            }
        }
    }

    private func loadImage(_ id: String) async {
        if let data = try? await app.api.downloadStudioFile(id: id, ext: "png"), let img = UIImage(data: data) {
            loadedImages[id] = img
            if let u = writeTemp(data: data, name: "\(id).png") { downloadedURLs[id] = u }
        }
    }

    private func loadVideo(_ id: String) async {
        message = "Скачиваю видео для просмотра…"
        guard let data = try? await app.api.downloadStudioFile(id: id, ext: "mp4") else {
            message = "Не удалось скачать MP4"; return
        }
        if let url = writeTemp(data: data, name: "\(id).mp4") {
            downloadedURLs[id] = url
            message = ""
        }
    }

    private func writeTemp(data: Data, name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url); return url } catch { return nil }
    }

    private func shareImage(_ id: String) {
        Task { @MainActor in
            var data = downloadedURLs[id].flatMap { try? Data(contentsOf: $0) }
            if data == nil, let img = loadedImages[id] { data = img.pngData() }
            if data == nil { data = try? await app.api.downloadStudioFile(id: id, ext: "png") }
            if let data, let u = writeTemp(data: data, name: "\(id).png") {
                SharePresenter.present([u])
            } else {
                message = "Не удалось подготовить файл для отправки"
            }
        }
    }

    private func playerFor(_ id: String, url: URL) -> AVPlayer {
        if let p = players[id] { return p }
        let p = AVPlayer(url: url)
        players[id] = p
        return p
    }

    private func saveToCloud(_ id: String) async {
        savingCloud.insert(id)
        defer { savingCloud.remove(id) }
        do {
            let path = try await app.api.aiSaveCloud(id: id, folder: "AI-Студия")
            cloudSaved[id] = path
            message = "Сохранено в облако: \(path)"
        } catch { message = "Облако: ошибка — \(error.localizedDescription)" }
    }

    private func deleteJob(_ job: StudioJobVM) async {
        deleting.insert(job.rawId)
        defer { deleting.remove(job.rawId) }
        do {
            try await app.api.aiDeleteJob(id: job.rawId)
            jobs.removeAll { $0.rawId == job.rawId }
            loadedImages.removeValue(forKey: job.rawId)
            downloadedURLs.removeValue(forKey: job.rawId)
            cloudSaved.removeValue(forKey: job.rawId)
            message = "Удалено"
        } catch {
            message = "Не удалось удалить: \(error.localizedDescription)"
        }
    }

    private func sendToSelected(job: StudioJobVM, sessionId: String, text: String) async -> (Bool, String) {
        let ext = job.kind == "video" ? "mp4" : "png"
        let mime = job.kind == "video" ? "video/mp4" : "image/png"
        guard let data = try? await app.api.downloadStudioFile(id: job.rawId, ext: ext) else {
            return (false, "Не удалось скачать файл генерации с сервера")
        }
        do {
            let up = try await app.api.uploadFile(data: data, filename: "\(job.rawId).\(ext)", mimeType: mime, onProgress: nil)
            let caption = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalText = caption.isEmpty ? "Результат из AI-Студии (запрос: \(job.prompt)) — посмотри и используй, если нужно." : caption
            _ = try await app.api.sendPrompt(sessionId: sessionId, text: finalText, model: "", permissionMode: "", planMode: false, thinking: "", attachments: [up])
            return (true, "Отправлено!")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

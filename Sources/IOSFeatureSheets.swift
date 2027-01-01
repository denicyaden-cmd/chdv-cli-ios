import SwiftUI
import AVFoundation
import AVKit

struct SigningStatusView: View {
    @EnvironmentObject var app: AppState
    @State private var info: IOSSigningSummary?
    @State private var loading = false
    @State private var actionMsg = ""
    @State private var busyAction = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let info {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Circle().fill(info.awake ? Color.green : Color.orange).frame(width: 9, height: 9)
                            Text(info.awake ? "iPhone на связи и разблокирован" : "iPhone сейчас спит (или Wi-Fi в сне)").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                            Spacer()
                        }
                        Text(info.awake ? "Установка по Wi-Fi возможна прямо сейчас." : "Авто-установка сама подождёт, пока ты разблокируешь экран — ничего нажимать не нужно.").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))

                    VStack(spacing: 12) {
                        ForEach(info.apps) { a in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(a.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Spacer()
                                    if a.daysLeft >= 0 {
                                        Text("осталось \(String(format: "%.1f", a.daysLeft)) дн")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(a.daysLeft <= 2 ? Color.red : (a.daysLeft <= 4 ? Color.orange : Color.green))
                                            .padding(.horizontal, 8).padding(.vertical, 3)
                                            .background(Capsule().fill((a.daysLeft <= 2 ? Color.red : Color.green).opacity(0.12)))
                                    }
                                }
                                Text("На телефоне: \(a.version)\(a.build.isEmpty ? "" : " (\(a.build))")").font(.caption).foregroundStyle(.secondary)
                                if !a.until.isEmpty {
                                    Text("Подпись действует до: \(a.until)").font(.caption2).foregroundStyle(.secondary)
                                } else {
                                    Text("Дата подписи уточнится после проверки").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(14).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Авто-установка новых сборок IPA", isOn: Binding(
                            get: { info.autoEnabled },
                            set: { val in Task { try? await app.api.iosAutoToggle(val); await load() } }
                        ))
                        .tint(Brand.accent)
                        if !info.autoLastResult.isEmpty {
                            Text(info.autoLastResult).font(.caption2).foregroundStyle(.secondary)
                        }
                        if !info.autoQueue.isEmpty {
                            Text("В очереди на установку файлов: \(info.autoQueue.count)").font(.caption2).foregroundStyle(Brand.accent)
                        }
                        Text("Как работает автомат: новые сборки с CI падают в очередь сервера. Сторож ставит их по Wi-Fi, как только экран телефона разблокирован, проверяет версию через систему телефона и присылает подтверждение в MAX. Подписи профилей сам обновляет sideloop (и перепроверка ниже), а при сбое Apple (17) сторож честно встаёт на паузу 30 минут, не перегружая вход в аккаунт.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 16))

                    Button {
                        Task { await enqueueLatest() }
                    } label: {
                        Label("Поставить последнюю собранную версию в очередь", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 13))
                    }.buttonStyle(.plain).disabled(busyAction)

                    Button {
                        Task { await recheckSign() }
                    } label: {
                        Text("Перепроверить подписи сейчас").font(.subheadline.weight(.medium)).foregroundStyle(Brand.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }.disabled(busyAction)

                    if !actionMsg.isEmpty {
                        Text(actionMsg).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12).background(Color(UIColor.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    VStack(spacing: 10) { ProgressView(); Text(loading ? "Проверяю телефон и подписи…" : "Загрузка…").font(.caption).foregroundStyle(.secondary) }
                        .padding(30)
                }
            }
            .padding(16)
        }
        .navigationTitle("Подписи iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        loading = true
        info = try? await app.api.iosSigning()
        loading = false
    }

    private func enqueueLatest() async {
        busyAction = true
        do {
            let r = try await app.api.iosInstallLatest()
            actionMsg = "Поставлено в очередь: \(r). Держи экран iPhone разблокированным около минуты — сторож установит сам и пришлёт MAX-уведомление."
            await load()
        } catch {
            actionMsg = "Не удалось: \(error.localizedDescription)"
        }
        busyAction = false
    }

    private func recheckSign() async {
        busyAction = true
        actionMsg = "Перепроверяю подписи на телефоне…"
        do {
            let r = try await app.api.iosRefreshSign()
            actionMsg = r
        } catch {
            actionMsg = error.localizedDescription
        }
        await load()
        busyAction = false
    }
}

struct StudioJobVM: Identifiable, Hashable {
    var id: String { rawId }
    let rawId: String
    let kind: String
    let status: String
    let prompt: String
    let text: String
    let error: String
    let hasFile: Bool
    let size: Int
}

struct AIShopStudioSheet: View {
    var onSendMedia: (Data, String, String, Bool) -> Void
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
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
    @State private var players: [String: AVPlayer] = [:]
    @State private var loadingImages: Set<String> = []
    @State private var deleteTarget: StudioJobVM?
    @State private var deleting: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section("Что делаем") {
                    Picker("Тип", selection: $mode) {
                        Text("Картинка").tag("image")
                        Text("Видео").tag("video")
                    }.pickerStyle(.segmented)
                    TextEditor(text: $prompt).frame(minHeight: 90).overlay(alignment: .topLeading) {
                        if prompt.isEmpty { Text(mode == "image" ? "Опиши картинку или постер…" : "Опиши сцену и движение для ролика…").foregroundStyle(.secondary).padding(.top, 8).allowsHitTesting(false) }
                    }
                    if mode == "image" {
                        Picker("Качество", selection: $quality) {
                            Text("Эконом").tag("low")
                            Text("Стандарт").tag("medium")
                            Text("Высокое").tag("high")
                        }
                    } else {
                        Picker("Модель видео", selection: $model) {
                            Text("Kling v3 (качество)").tag("kling-video-v3")
                            Text("Minimax H3 (быстрее)").tag("minimax-video-h3")
                        }
                        Picker("Формат кадра", selection: $aspect) {
                            Text("16:9 гориз.").tag("16:9")
                            Text("9:16 вертик.").tag("9:16")
                            Text("1:1 квадрат").tag("1:1")
                        }.pickerStyle(.segmented)
                        Stepper("Длительность: \(duration) сек", value: $duration, in: 3...15)
                    }
                    Button {
                        Task { await startGen() }
                    } label: {
                        HStack {
                            if busy { ProgressView().scaleEffect(0.8) }
                            Text(busy ? "Отправляю задачу…" : (mode == "image" ? "Сгенерировать картинку" : "Сгенерировать видео")).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(.white).background(Brand.accent).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain).disabled(busy || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Генерация идёт в фоне на сервере и тратит токены провайдера AIShop — можно закрыть это окно, задача не прервётся.")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if !message.isEmpty {
                    Section { Text(message).font(.caption).foregroundStyle(message.contains("Сохранено") ? Brand.accent : .primary) }
                }

                Section("Последние генерации") {
                    if jobs.isEmpty { Text("Пока пусто").font(.caption).foregroundStyle(.secondary) }
                    ForEach(jobs.filter { $0.kind != "transcribe" }) { j in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(j.kind == "video" ? "🎬 Видео" : "🖼 Картинка").font(.caption.weight(.semibold))
                                Text(j.status == "done" ? "· готово" : (j.status == "error" ? "· ошибка" : "· выполняется…"))
                                    .font(.caption2).foregroundStyle(j.status == "error" ? Color.red : (j.status == "done" ? Brand.accent : Color.secondary))
                                Spacer()
                                if j.status == "running" { ProgressView().scaleEffect(0.7) }
                            }
                            Text(j.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            if !j.error.isEmpty { Text(j.error).font(.caption2).foregroundStyle(.red) }
                            if j.status == "done", j.kind == "image", j.hasFile {
                                if let img = loadedImages[j.rawId] {
                                    Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10))
                                } else {
                                    Button("Показать картинку") { Task { await loadImage(j.rawId) } }.font(.caption.weight(.semibold)).tint(Brand.accent)
                                }
                            }
                            if j.status == "done", j.kind == "video", j.hasFile {
                                if let u = downloadedURLs[j.rawId] {
                                    VideoPlayer(player: playerFor(j.rawId, url: u)).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 10))
                                    Button("Поделиться / сохранить на телефон") { SharePresenter.present([u]) }.font(.caption.weight(.semibold)).tint(Brand.accent)
                                } else {
                                    Button("Загрузить MP4 для просмотра (\(max(1, j.size / 1_000_000)) МБ)") { Task { await loadVideo(j.rawId) } }
                                        .font(.caption.weight(.semibold)).tint(Brand.accent)
                                }
                            }
                            if j.status == "done", j.hasFile {
                                HStack {
                                    Button(cloudSaved[j.rawId] == nil ? "Положить в облако" : "Сохранено ✓") { Task { await saveToCloud(j.rawId) } }
                                        .font(.caption.weight(.semibold)).foregroundStyle(Brand.accent).disabled(cloudSaved[j.rawId] != nil)
                                }
                                if let cp = cloudSaved[j.rawId] { Text(cp).font(.caption2).foregroundStyle(Brand.accent) }
                                HStack(spacing: 10) {
                                    Button("В поле ввода") { Task { await sendMediaToChat(j, auto: false) } }
                                        .font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Brand.accent.opacity(0.14)).clipShape(Capsule())
                                    Button("Отправить в чат") { Task { await sendMediaToChat(j, auto: true) } }
                                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Brand.accent).clipShape(Capsule())
                                }.buttonStyle(.plain).padding(.top, 2)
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
            .navigationTitle("AI-Студия AIShop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } } }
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
        busy = true
        message = ""
        do {
            if mode == "image" {
                _ = try await app.api.aiGenerateImage(prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines), quality: quality)
            } else {
                _ = try await app.api.aiGenerateVideo(prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines), model: model, duration: duration, aspect: aspect)
            }
            prompt = ""
            message = mode == "video" ? "Задача видео запущена! Обычно занимает 2–8 минут — можно закрыть окно, я сообщу статус в списке ниже (или в MAX через уведомления)." : "Задача на картинку запущена — обычно до 1–2 минут."
            await refreshJobs()
        } catch {
            message = "Ошибка запуска: \(error.localizedDescription)"
        }
        busy = false
    }

    private func playerFor(_ id: String, url: URL) -> AVPlayer {
        if let p = players[id] { return p }
        let p = AVPlayer(url: url)
        players[id] = p
        return p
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

    private func sendMediaToChat(_ j: StudioJobVM, auto: Bool) async {
        let ext = j.kind == "video" ? "mp4" : "png"
        let mime = j.kind == "video" ? "video/mp4" : "image/png"
        message = "Загружаю файл для отправки в чат…"
        guard let data = try? await app.api.downloadStudioFile(id: j.rawId, ext: ext) else {
            message = "Не удалось загрузить файл — проверь, что нажал «Отправить в чат» на готовом файле."
            return
        }
        message = ""
        let name = "\(j.rawId).\(ext)"
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onSendMedia(data, name, mime, auto)
        }
    }

    private func loadImage(_ id: String) async {
        guard let data = try? await app.api.downloadStudioFile(id: id, ext: "png"), let img = UIImage(data: data) else {
            message = "Не удалось загрузить картинку"; return
        }
        loadedImages[id] = img
    }

    private func loadVideo(_ id: String) async {
        message = "Скачиваю видео на телефон…"
        guard let data = try? await app.api.downloadStudioFile(id: id, ext: "mp4") else {
            message = "Не удалось скачать MP4"; return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chdv-\(id).mp4")
        do {
            try data.write(to: url)
            downloadedURLs[id] = url
            message = ""
        } catch {
            message = error.localizedDescription
        }
    }

    private func saveToCloud(_ id: String) async {
        do {
            let path = try await app.api.aiSaveCloud(id: id, folder: "AI-Студия")
            cloudSaved[id] = path
            message = "Сохранено: \(path)"
        } catch {
            message = "Облако: \(error.localizedDescription)"
        }
    }
}

struct StudioShareItem: Identifiable {
    let id = UUID()
    let urls: [URL]
}

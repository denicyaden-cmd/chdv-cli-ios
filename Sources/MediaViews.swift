import SwiftUI
import UIKit
import QuickLook
import ObjectiveC

struct MediaRef: Codable, Hashable {
    var fileId: String
    var name: String
    var isImage: Bool
    var size: Int

    static func from(json: [String: Any]) -> MediaRef {
        MediaRef(fileId: json.s("file_id"), name: json.s("name", default: "Файл"),
                 isImage: json.s("kind") == "image", size: json.i("size") ?? 0)
    }
}

final class MediaDataLoader {
    static let shared = MediaDataLoader()
    private let cache = NSCache<NSString, NSData>()
    private let lock = NSLock()

    private init() {}

    func load(api: APIClient, sessionId: String, fileId: String) async throws -> Data {
        guard !fileId.isEmpty else { throw ClientError(message: "Пустой ID файла") }
        let key = "\(sessionId)|\(fileId)" as NSString
        if let d = cache.object(forKey: key) as Data? { return d }
        let (data, _) = try await api.sessionMediaData(sessionId: sessionId, fileId: fileId)
        lock.lock(); cache.setObject(data as NSData, forKey: key, cost: data.count); lock.unlock()
        return data
    }
}

struct RemoteOrLocalThumb: View {
    let localData: Data?
    let fileId: String
    let sessionId: String
    let api: APIClient
    let side: CGFloat
    @State private var img: UIImage?

    var body: some View {
        ZStack {
            if let img {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.12)
                ProgressView().scaleEffect(0.7)
            }
        }
        .frame(width: side, height: side)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: fileId) {
            guard img == nil else { return }
            if let d = localData, let u = UIImage(data: d) { img = u; return }
            if let d = try? await MediaDataLoader.shared.load(api: api, sessionId: sessionId, fileId: fileId),
               let u = UIImage(data: d) {
                img = u
            }
        }
    }
}

struct BubbleAttachmentsView: View {
    let attachments: [MediaRef]
    let localImages: [Data]
    let sessionId: String
    let api: APIClient
    @State private var loadingFull = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(attachments.enumerated()), id: \.offset) { idx, att in
                if att.isImage {
                    Button {
                        guard !loadingFull else { return }
                        Task {
                            loadingFull = true
                            defer { loadingFull = false }
                            if let d = localImages.indices.contains(idx) ? localImages[idx] : nil,
                               let u = UIImage(data: d) {
                                await MainActor.run { ImageViewerPresenter.present(u) }
                            } else if let d = try? await MediaDataLoader.shared.load(api: api, sessionId: sessionId, fileId: att.fileId),
                                      let u = UIImage(data: d) {
                                await MainActor.run { ImageViewerPresenter.present(u) }
                            }
                        }
                    } label: {
                        RemoteOrLocalThumb(localData: localImages.indices.contains(idx) ? localImages[idx] : nil,
                                           fileId: att.fileId, sessionId: sessionId, api: api, side: 170)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        Task { await downloadAndOpen(att) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.fill").foregroundStyle(Brand.cyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(att.name).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                if att.size > 0 {
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(att.size), countStyle: .file))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.black.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func downloadAndOpen(_ att: MediaRef) async {
        guard let (data, _) = try? await api.sessionMediaData(sessionId: sessionId, fileId: att.fileId) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(att.name.isEmpty ? "file" : att.name)
        try? data.write(to: url)
        QuickLookPresenter.present(url: url)
    }
}

struct FullScreenImageView: View {
    let image: UIImage
    let onClose: () -> Void
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var shareURL: URL?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image)
                .resizable().scaledToFit()
                .scaleEffect(scale)
                .gesture(MagnificationGesture().onChanged { v in
                    scale = min(6.0, max(0.8, lastScale * v))
                }.onEnded { _ in lastScale = scale })
                .onTapGesture(count: 2) {
                    withAnimation { scale = scale > 1.05 ? 1.0 : 2.0; lastScale = scale }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if let shareURL {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up").font(.title3).foregroundStyle(.white)
                            .padding(8).background(Color.white.opacity(0.15)).clipShape(Circle())
                    }
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 32)).foregroundStyle(.white, Color.black.opacity(0.55))
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .onAppear {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("chdv-photo-\(Int(Date().timeIntervalSince1970)).png")
            try? image.pngData()?.write(to: u)
            shareURL = u
        }
    }
}

enum QuickLookPresenter {
    private static var assocKey: UInt8 = 0

    static func present(url: URL) {
        DispatchQueue.main.async {
            let vc = QLPreviewController()
            let provider = QuickItemProvider(url: url)
            objc_setAssociatedObject(vc, &assocKey, provider, .OBJC_ASSOCIATION_RETAIN)
            vc.dataSource = provider
            guard let top = topViewController() else { return }
            top.present(vc, animated: true)
        }
    }

    private final class QuickItemProvider: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as QLPreviewItem }
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let win = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
        var vc = win?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}


enum ImageViewerPresenter {
    static func present(_ image: UIImage) {
        DispatchQueue.main.async {
            guard let top = QuickLookPresenter.topViewController() else { return }
            let host = UIHostingController(rootView: FullScreenImageView(image: image, onClose: {
                UIViewController.currentTop()?.dismiss(animated: true)
            }))
            host.modalPresentationStyle = .fullScreen
            host.view.backgroundColor = .black
            host.modalTransitionStyle = .crossDissolve
            top.present(host, animated: true)
        }
    }
}

private extension UIViewController {
    static func currentTop() -> UIViewController? {
        QuickLookPresenter.topViewController()
    }
}

import SwiftUI

@main
struct WatermarkApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}

// 卡密已在 v2.0 取消（需求变更），所以这里直接进主界面。
// 要恢复按台卖卡：把下面换成
//     if LicenseGate().unlocked { ContentView() } else { ActivateView() }
// ActivateView.swift / License.swift 都还在，工程不需要动别的。

// MARK: - 状态

@MainActor
final class AppModel: ObservableObject {
    @Published var input: String = ""
    @Published var info: VideoInfo?
    @Published var busy = false
    @Published var progress: Double = 0
    @Published var status: String = ""
    @Published var errorText: String?
    @Published var toast: String?
    @Published var cookie: String {
        didSet { UserDefaults.standard.set(cookie, forKey: "wm.cookie") }
    }
    /// 网页版地址：转文字在手机上靠它（本地跑 whisper 不现实，模型 250MB 且很吃 CPU）
    @Published var webAppURL: String {
        didSet { UserDefaults.standard.set(webAppURL, forKey: "wm.webapp") }
    }

    init() {
        cookie = UserDefaults.standard.string(forKey: "wm.cookie") ?? ""
        webAppURL = UserDefaults.standard.string(forKey: "wm.webapp") ?? ""
    }

    var detected: Platform { Platform.detect(input) }

    func parse() async {
        guard !busy else { return }
        errorText = nil
        info = nil
        busy = true
        status = "解析中…"
        defer { busy = false }

        switch await Resolver.shared.resolve(text: input, cookie: cookie) {
        case .success(let v):
            info = v
            status = ""
        case .failure(let e):
            errorText = e.localizedDescription
            status = ""
        }
    }

    func downloadAndSave() async {
        guard let info, let video = info.video, !busy else { return }
        busy = true
        errorText = nil
        progress = 0
        defer { busy = false }

        do {
            let base = Paths.safeName(info.title.isEmpty ? "video" : info.title, ext: ".mp4")
            var tempFiles: [URL] = []

            status = "下载视频流…"
            let videoURL = try await FileDownloader().download(
                url: video.url,
                headers: headers(for: video),
                to: Paths.downloads.appendingPathComponent("v_" + base)
            ) { p, t in
                Task { @MainActor in
                    self.progress = p * (info.audio == nil ? 1.0 : 0.75)
                    self.status = "下载视频 \(t)"
                }
            }
            tempFiles.append(videoURL)

            var finalURL = videoURL
            if let audio = info.audio {
                status = "下载音频…"
                let audioURL = try await FileDownloader().download(
                    url: audio.url,
                    headers: headers(for: audio),
                    to: Paths.downloads.appendingPathComponent("a_" + base)
                ) { p, t in
                    Task { @MainActor in
                        self.progress = 0.75 + p * 0.2
                        self.status = "下载音频 \(t)"
                    }
                }
                tempFiles.append(audioURL)

                status = "合并音视频…"
                progress = 0.96
                finalURL = try await MediaMerger.merge(
                    video: videoURL, audio: audioURL,
                    output: Paths.downloads.appendingPathComponent(base))
                tempFiles.append(finalURL)
            }

            status = "存到相册…"
            progress = 0.99
            try await PhotoSaver.saveVideo(at: finalURL)

            progress = 1
            status = "已保存到相册"
            toast = "✅ 已保存到相册，共 \(Self.sizeText(finalURL))"
            for f in tempFiles { try? FileManager.default.removeItem(at: f) }
        } catch {
            errorText = error.localizedDescription
            status = ""
        }
    }

    private func headers(for src: MediaSource) -> [String: String] {
        var h: [String: String] = [:]
        if let r = src.referer { h["Referer"] = r }
        if let u = src.userAgent { h["User-Agent"] = u }
        if !cookie.isEmpty { h["Cookie"] = cookie }
        return h
    }

    nonisolated static func sizeText(_ url: URL) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return FileDownloader.mb(size)
    }
}

import AVFoundation
import Foundation
import Photos
import UIKit

// MARK: - 单文件下载（带进度）

final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

    private var session: URLSession!
    private var continuation: CheckedContinuation<URL, Error>?
    private var destination: URL?
    private var progressHandler: ((Double, String) -> Void)?
    private var lastEmit: CFTimeInterval = 0

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 3600
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    /// 下载到 destination。headers 里要带 Referer，否则 B 站等会 403。
    func download(url: URL,
                  headers: [String: String],
                  to destination: URL,
                  onProgress: @escaping (Double, String) -> Void) async throws -> URL {
        self.destination = destination
        self.progressHandler = onProgress

        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let task = self.session.downloadTask(with: req)
            task.resume()
        }
    }

    // 进度
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let now = CACurrentMediaTime()
        guard now - lastEmit > 0.12 || totalBytesWritten == totalBytesExpectedToWrite else { return }
        lastEmit = now
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let text = "\(Self.mb(totalBytesWritten)) / \(Self.mb(totalBytesExpectedToWrite))"
        progressHandler?(p, text)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let dest = destination else { return }
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: dest)
            continuation?.resume(returning: dest)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error else { return }          // 成功分支已在上面 resume
        continuation?.resume(throwing: error)
        continuation = nil
    }

    static func mb(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1024 / 1024
        return mb >= 1 ? String(format: "%.1f MB", mb) : String(format: "%.0f KB", Double(bytes) / 1024)
    }
}

// MARK: - 音视频合并（B 站 DASH）

enum MediaMerger {
    static func merge(video: URL, audio: URL, output: URL) async throws -> URL {
        let vAsset = AVURLAsset(url: video)
        let aAsset = AVURLAsset(url: audio)
        let comp = AVMutableComposition()

        let vDur = try await vAsset.load(.duration)
        let aDur = try await aAsset.load(.duration)

        if let vTrack = try await vAsset.loadTracks(withMediaType: .video).first,
           let compV = comp.addMutableTrack(withMediaType: .video,
                                            preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compV.insertTimeRange(CMTimeRange(start: .zero, duration: vDur),
                                      of: vTrack, at: .zero)
        }
        if let aTrack = try await aAsset.loadTracks(withMediaType: .audio).first,
           let compA = comp.addMutableTrack(withMediaType: .audio,
                                            preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compA.insertTimeRange(CMTimeRange(start: .zero, duration: aDur),
                                      of: aTrack, at: .zero)
        }

        try? FileManager.default.removeItem(at: output)
        guard let exporter = AVAssetExportSession(asset: comp,
                                                 presetName: AVAssetExportPresetHighestQuality)
        else { throw ResolveError.parsing("无法创建导出会话") }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        exporter.audioTimePitchAlgorithm = .spectral

        // iOS 18 有原生 async export()，这里统一用回调版兼容 iOS 16
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            exporter.exportAsynchronously {
                switch exporter.status {
                case .completed: cont.resume()
                case .failed, .cancelled:
                    cont.resume(throwing: exporter.error ?? ResolveError.parsing("合并失败"))
                default:
                    cont.resume(throwing: ResolveError.parsing("合并被中断"))
                }
            }
        }
        return output
    }
}

// MARK: - 存到相册

enum PhotoSaver {
    static func saveVideo(at url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        switch status {
        case .authorized, .limited:
            break
        case .denied, .restricted:
            throw ResolveError.parsing("没有相册权限，请到「设置 → 隐私 → 照片」里打开")
        default:
            throw ResolveError.parsing("相册权限未授予")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}

// MARK: - 保存位置

enum Paths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var downloads: URL {
        let d = documents.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func safeName(_ raw: String, ext: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        name = name.components(separatedBy: bad).joined(separator: "_")
        if name.count > 60 { name = String(name.prefix(60)) }
        if name.isEmpty { name = "video" }
        return name + ext
    }
}

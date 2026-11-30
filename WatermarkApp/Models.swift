import Foundation

// MARK: - 平台

enum Platform: String, CaseIterable {
    case douyin = "抖音"
    case bilibili = "哔哩哔哩"
    case xiaohongshu = "小红书"
    case kuaishou = "快手"
    case generic = "通用"

    var displayName: String { rawValue }

    static func detect(_ text: String) -> Platform {
        let t = text.lowercased()
        if t.contains("douyin.com") || t.contains("iesdouyin") { return .douyin }
        if t.contains("bilibili.com") || t.contains("b23.tv") || t.contains("bili2233") { return .bilibili }
        if t.contains("xhslink.com") || t.contains("xiaohongshu.com") { return .xiaohongshu }
        if t.contains("kuaishou.com") || t.contains("gifshow.com") { return .kuaishou }
        return .generic
    }
}

// MARK: - 结果模型

struct MediaSource: Identifiable {
    let id = UUID()
    let url: URL
    let referer: String?
    let userAgent: String?
    let qualityLabel: String
    let width: Int
    let height: Int
    var kind: Kind = .video

    enum Kind { case video, audio, hls }
}

struct VideoInfo {
    let platform: Platform
    var title: String = ""
    var author: String = ""
    var coverURL: String = ""
    var duration: Double = 0
    var video: MediaSource?
    var audio: MediaSource?
    var notes: [String] = []
    var watermarkFree: Bool = true
}

enum ResolveError: LocalizedError {
    case badURL
    case noVideoID
    case noStream
    case http(Int)
    case parsing(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "没在输入里找到可用链接"
        case .noVideoID: return "没能从链接里解析出作品 ID"
        case .noStream: return "平台没返回可下载的视频流"
        case .http(let c): return "平台返回 HTTP \(c)"
        case .parsing(let m): return "解析失败：\(m)"
        }
    }
}

// MARK: - 小工具

enum UA {
    static let ios = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
    static let pc = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
}

enum TextUtil {
    /// 从一段分享文案里提出第一个 http(s) 链接
    static func firstURL(in text: String) -> URL? {
        let pattern = #"https?://[^\s\u4e00-\u9fff，。！？、；："'<>【】()（）]+"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        var s = ns.substring(with: m.range)
        while let last = s.last, ".,;:)]】".contains(last) { s.removeLast() }
        return URL(string: s)
    }

    /// 从 HTML 里截取 marker 之后的第一个平衡 JSON 对象
    static func balancedJSON(in html: String, after marker: String) -> String? {
        guard let markerRange = html.range(of: marker) else { return nil }
        let tail = html[markerRange.upperBound...]
        guard let start = tail.firstIndex(of: "{") else { return nil }

        var depth = 0
        var inString = false
        var escaped = false
        var idx = start
        while idx < html.endIndex {
            let c = html[idx]
            if inString {
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
            } else {
                if c == "\"" { inString = true }
                else if c == "{" { depth += 1 }
                else if c == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[start...idx])
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    static func matches(_ pattern: String, in text: String, group: Int = 1) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
        else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > group else { return nil }
            let r = m.range(at: group)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    static func firstMatch(_ pattern: String, in text: String, group: Int = 1) -> String? {
        matches(pattern, in: text, group: group).first
    }

    /// 抖音的 JSON 里偶尔有裸 undefined，替换掉才能解
    static func sanitizedJSON(_ raw: String) -> Data? {
        let fixed = raw
            .replacingOccurrences(of: ":undefined", with: ":null")
            .replacingOccurrences(of: ":undefined,", with: ":null,")
        return fixed.data(using: .utf8)
    }
}

// MARK: - 网络

final class HTTP {
    static let shared = HTTP()

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.httpAdditionalHeaders = [
            "Accept-Language": "zh-CN,zh;q=0.9",
            "Accept": "*/*",
        ]
        session = URLSession(configuration: cfg)
    }

    func data(url: URL, headers: [String: String] = [:]) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return try await session.data(for: req)
    }

    func text(url: URL, headers: [String: String] = [:]) async throws -> (String, URL) {
        let (data, resp) = try await data(url: url, headers: headers)
        let finalURL = resp.url ?? url
        let body = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return (body, finalURL)
    }
}

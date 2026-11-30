import Foundation

/// 分享链接 → 无水印直链。
/// 逻辑和电脑版 core/resolver.py 一一对应，只是换成了 async/await。
final class Resolver {

    static let shared = Resolver()

    func resolve(text: String, cookie: String = "") async -> Result<VideoInfo, Error> {
        guard let url = TextUtil.firstURL(in: text) else {
            return .failure(ResolveError.badURL)
        }
        let platform = Platform.detect(url.absoluteString)
        do {
            var info: VideoInfo
            switch platform {
            case .douyin:       info = try await resolveDouyin(url, cookie: cookie)
            case .bilibili:     info = try await resolveBilibili(url)
            case .xiaohongshu:  info = try await resolveXiaohongshu(url, cookie: cookie)
            case .kuaishou:     info = try await resolveKuaishou(url, cookie: cookie)
            case .generic:      info = try await resolveGeneric(url)
            }
            if info.video == nil { throw ResolveError.noStream }
            return .success(info)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - 抖音

    private func resolveDouyin(_ url: URL, cookie: String) async throws -> VideoInfo {
        var headers = ["User-Agent": UA.ios, "Referer": "https://www.douyin.com/"]
        if !cookie.isEmpty { headers["Cookie"] = cookie }

        // 短链会被 302 到 https://www.douyin.com/video/<id>
        let (_, finalURL) = try await HTTP.shared.text(url: url, headers: headers)
        var awemeID = TextUtil.firstMatch(#"/(?:video|note|share/video)/(\d{6,})"#,
                                          in: finalURL.absoluteString)
        if awemeID == nil {
            awemeID = TextUtil.firstMatch(#"modal_id=(\d{6,})"#, in: url.absoluteString)
        }
        guard let awemeID else { throw ResolveError.noVideoID }

        var info = VideoInfo(platform: .douyin)
        info.notes.append("作品 ID：\(awemeID)")

        // 分享页里带 _ROUTER_DATA，里面有完整的 video 结构
        let shareURL = URL(string: "https://www.iesdouyin.com/share/video/\(awemeID)/")!
        let (html, _) = try await HTTP.shared.text(url: shareURL, headers: [
            "User-Agent": UA.ios,
            "Referer": "https://www.iesdouyin.com/",
        ])

        guard let jsonText = TextUtil.balancedJSON(in: html, after: "_ROUTER_DATA"),
              let jsonData = TextUtil.sanitizedJSON(jsonText),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else {
            throw ResolveError.parsing("分享页结构变了（可能需要 Cookie 或作品已删除）")
        }

        guard let item = Self.firstVideoItem(in: root) else {
            throw ResolveError.parsing("没在分享页里找到视频条目")
        }
        info.title = (item["desc"] as? String) ?? ""
        if let author = item["author"] as? [String: Any] {
            info.author = (author["nickname"] as? String) ?? ""
        }
        if let ms = item["duration"] as? Int { info.duration = Double(ms) / 1000.0 }

        guard let video = item["video"] as? [String: Any] else {
            throw ResolveError.parsing("条目里没有 video 字段")
        }
        info.coverURL = ((video["cover"] as? [String: Any])?["url_list"] as? [String])?.first ?? ""

        // 优先级：bit_rate 最高档 → play_addr → 用 video_id 拼官方播放接口
        var candidates: [MediaSource] = []
        let baseW = video["width"] as? Int ?? 0
        let baseH = video["height"] as? Int ?? 0
        let dlHeaders = ["User-Agent": UA.ios, "Referer": "https://www.douyin.com/"]

        func push(_ playAddr: [String: Any]?, label: String) {
            guard let addrs = playAddr?["url_list"] as? [String] else { return }
            for raw in addrs {
                guard var u = URL(string: raw) else { continue }
                // playwm 是带水印版本，换成 play 就是无水印源
                if var comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
                    comps.path = comps.path
                        .replacingOccurrences(of: "/playwm/", with: "/play/")
                        .replacingOccurrences(of: "playwm", with: "play")
                    if let fixed = comps.url { u = fixed }
                }
                candidates.append(MediaSource(url: u, referer: "https://www.douyin.com/",
                                              userAgent: UA.ios, qualityLabel: label,
                                              width: baseW, height: baseH))
            }
        }

        if let rates = video["bit_rate"] as? [[String: Any]] {
            let sorted = rates.sorted {
                (($0["width"] as? Int ?? 0) * ($0["height"] as? Int ?? 0)) >
                (($1["width"] as? Int ?? 0) * ($1["height"] as? Int ?? 0))
            }
            for tier in sorted {
                let w = tier["width"] as? Int ?? 0
                let h = tier["height"] as? Int ?? 0
                push(tier["play_addr"] as? [String: Any], label: "\(w)x\(h)")
            }
        }
        push(video["play_addr_265"] as? [String: Any], label: "H.265")
        push(video["play_addr_h264"] as? [String: Any], label: "原画")
        push(video["play_addr"] as? [String: Any], label: "原画")

        if let playAddr = video["play_addr"] as? [String: Any],
           let uri = playAddr["uri"] as? String,
           let u = URL(string: "https://www.douyin.com/aweme/v1/play/?video_id=\(uri)&ratio=1080p&line=0") {
            candidates.append(MediaSource(url: u, referer: "https://www.douyin.com/",
                                          userAgent: UA.ios, qualityLabel: "1080P",
                                          width: baseW, height: baseH))
        }

        guard let best = candidates.first else { throw ResolveError.noStream }
        info.video = best
        info.watermarkFree = true
        info.notes.append("平台直链本身无水印（playwm → play）")
        return info
    }

    /// 递归找第一个像视频条目的字典
    private static func firstVideoItem(in node: Any, depth: Int = 0) -> [String: Any]? {
        if depth > 8 { return nil }
        if let dict = node as? [String: Any] {
            if dict["aweme_id"] != nil, dict["video"] != nil { return dict }
            if let list = dict["item_list"] as? [[String: Any]], let first = list.first,
               first["video"] != nil {
                return first
            }
            for (_, v) in dict {
                if let found = firstVideoItem(in: v, depth: depth + 1) { return found }
            }
        } else if let arr = node as? [Any] {
            for v in arr {
                if let found = firstVideoItem(in: v, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    // MARK: - B 站

    private func resolveBilibili(_ url: URL) async throws -> VideoInfo {
        let pcHeaders = ["User-Agent": UA.pc, "Referer": "https://www.bilibili.com/"]

        var bvid = TextUtil.firstMatch(#"(BV[0-9A-Za-z]{10})"#, in: url.absoluteString)
        var aid: String? = TextUtil.firstMatch(#"av(\d{3,})"#, in: url.absoluteString)
        if bvid == nil {
            let (_, finalURL) = try await HTTP.shared.text(url: url, headers: pcHeaders)
            bvid = TextUtil.firstMatch(#"(BV[0-9A-Za-z]{10})"#, in: finalURL.absoluteString)
            if aid == nil {
                aid = TextUtil.firstMatch(#"av(\d+)"#, in: finalURL.absoluteString)
            }
        }
        guard bvid != nil || aid != nil else { throw ResolveError.noVideoID }

        var query = bvid.map { "bvid=\($0)" } ?? "aid=\(aid!)"
        let api = URL(string: "https://api.bilibili.com/x/web-interface/view?\(query)")!
        let (body, _) = try await HTTP.shared.text(url: api, headers: pcHeaders)

        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["code"] as? Int) == 0,
              let d = root["data"] as? [String: Any]
        else { throw ResolveError.parsing("B 站视频信息接口没返回数据") }

        var info = VideoInfo(platform: .bilibili)
        info.title = d["title"] as? String ?? ""
        info.author = (d["owner"] as? [String: Any])?["name"] as? String ?? ""
        info.coverURL = d["pic"] as? String ?? ""
        info.duration = d["duration"] as? Double ?? 0
        let realBvid = d["bvid"] as? String ?? bvid ?? ""
        let cid = String((d["pages"] as? [[String: Any]])?.first?["cid"] as? Int ?? 0)
        query = "bvid=\(realBvid)"

        // DASH：音视频分离，下载后要用 AVFoundation 合并
        let playURL = URL(string:
            "https://api.bilibili.com/x/player/playurl?\(query)&cid=\(cid)&qn=127&fnval=4048&fourk=1&fnver=0")!
        let (pbody, _) = try await HTTP.shared.text(url: playURL, headers: pcHeaders)
        guard let pdata = pbody.data(using: .utf8),
              let proot = try? JSONSerialization.jsonObject(with: pdata) as? [String: Any],
              let pd = proot["data"] as? [String: Any],
              let dash = pd["dash"] as? [String: Any]
        else { throw ResolveError.parsing("没拿到 DASH 流（可能要登录才能看高清）") }

        let videos = (dash["video"] as? [[String: Any]]) ?? []
        let audios = (dash["audio"] as? [[String: Any]]) ?? []

        let bestVideo = videos.max {
            (($0["width"] as? Int ?? 0) * ($0["height"] as? Int ?? 0)) <
            (($1["width"] as? Int ?? 0) * ($1["height"] as? Int ?? 0))
        }
        guard let v = bestVideo,
              let base = (v["baseUrl"] as? String) ?? (v["base_url"] as? String),
              let vurl = URL(string: base)
        else { throw ResolveError.noStream }

        info.video = MediaSource(url: vurl, referer: "https://www.bilibili.com/",
                                 userAgent: UA.pc,
                                 qualityLabel: "\(v["width"] as? Int ?? 0)x\(v["height"] as? Int ?? 0)",
                                 width: v["width"] as? Int ?? 0,
                                 height: v["height"] as? Int ?? 0)

        if let a = audios.max(by: { ($0["bandwidth"] as? Int ?? 0) < ($1["bandwidth"] as? Int ?? 0) }),
           let abase = (a["baseUrl"] as? String) ?? (a["base_url"] as? String),
           let aurl = URL(string: abase) {
            info.audio = MediaSource(url: aurl, referer: "https://www.bilibili.com/",
                                     userAgent: UA.pc, qualityLabel: "音频",
                                     width: 0, height: 0, kind: .audio)
        }

        info.notes.append("DASH 流：音视频分离，保存前会无损合并")
        if (info.video?.height ?? 0) <= 480 {
            info.notes.append("未登录时 B 站只给 480P")
        }
        return info
    }

    // MARK: - 小红书

    private func resolveXiaohongshu(_ url: URL, cookie: String) async throws -> VideoInfo {
        var headers = ["User-Agent": UA.pc, "Referer": "https://www.xiaohongshu.com/"]
        if !cookie.isEmpty { headers["Cookie"] = cookie }

        let (_, finalURL) = try await HTTP.shared.text(url: url, headers: headers)
        var noteID = TextUtil.firstMatch(#"/(?:explore|discovery/item)/([0-9a-fA-F]{20,})"#,
                                         in: url.absoluteString)
        if noteID == nil {
            noteID = TextUtil.firstMatch(#"/(?:explore|discovery/item)/([0-9a-fA-F]{20,})"#,
                                         in: finalURL.absoluteString)
        }
        guard let noteID else { throw ResolveError.noVideoID }

        var token = ""
        if let comps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false),
           let t = comps.queryItems?.first(where: { $0.name == "xsec_token" })?.value {
            token = t
        }

        var page = "https://www.xiaohongshu.com/explore/\(noteID)"
        if !token.isEmpty { page += "?xsec_token=\(token)&xsec_source=pc_share" }
        let (html, _) = try await HTTP.shared.text(url: URL(string: page)!, headers: headers)

        guard let jsonText = TextUtil.balancedJSON(in: html, after: "__INITIAL_STATE__"),
              let data = TextUtil.sanitizedJSON(jsonText),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw ResolveError.parsing("笔记页是空壳，请用 App「分享 → 复制链接」出来的地址")
        }

        var info = VideoInfo(platform: .xiaohongshu)
        let note = Self.findNote(in: root, noteID: noteID)
        info.title = (note?["title"] as? String) ?? (note?["desc"] as? String) ?? ""
        info.author = ((note?["user"] as? [String: Any])?["nickname"] as? String) ?? ""

        guard let video = note?["video"] as? [String: Any],
              let media = video["media"] as? [String: Any],
              let stream = media["stream"] as? [String: Any]
        else { throw ResolveError.parsing("这条笔记不是视频") }

        var best: MediaSource?
        for codec in ["h264", "h265", "av1"] {
            guard let list = stream[codec] as? [[String: Any]] else { continue }
            for item in list {
                let urlStr = (item["masterUrl"] as? String)
                    ?? ((item["backupUrls"] as? [String])?.first)
                guard let urlStr, let u = URL(string: urlStr) else { continue }
                let h = item["height"] as? Int ?? 0
                if best == nil || h > best!.height {
                    best = MediaSource(url: u, referer: "https://www.xiaohongshu.com/",
                                       userAgent: UA.pc, qualityLabel: "\(item["width"] as? Int ?? 0)x\(h)",
                                       width: item["width"] as? Int ?? 0, height: h)
                }
            }
        }
        guard let picked = best else { throw ResolveError.noStream }
        info.video = picked
        info.watermarkFree = true
        return info
    }

    private static func findNote(in root: [String: Any], noteID: String) -> [String: Any]? {
        guard let noteDict = root["note"] as? [String: Any],
              let detail = noteDict["noteDetailMap"] as? [String: Any] else { return nil }
        if let entry = detail[noteID] as? [String: Any],
           let note = entry["note"] as? [String: Any] {
            return note
        }
        for (_, v) in detail {
            if let entry = v as? [String: Any], let note = entry["note"] as? [String: Any] {
                return note
            }
        }
        return nil
    }

    // MARK: - 快手

    private func resolveKuaishou(_ url: URL, cookie: String) async throws -> VideoInfo {
        // 快手 web 端已上签名 + 验证码，没有 Cookie 基本拿不到，这里只做尽力尝试
        var headers = ["User-Agent": UA.pc, "Referer": "https://www.kuaishou.com/"]
        if !cookie.isEmpty { headers["Cookie"] = cookie }

        let (html, finalURL) = try await HTTP.shared.text(url: url, headers: headers)
        var info = VideoInfo(platform: .kuaishou)
        info.title = TextUtil.firstMatch(#"<title>(.*?)</title>"#, in: html) ?? ""

        let pid = TextUtil.firstMatch(#"/(?:short-video|photo|fw/photo)/([0-9A-Za-z_-]{5,})"#,
                                      in: finalURL.absoluteString)
        if let pid { info.notes.append("作品 ID：\(pid)") }

        var found: [MediaSource] = []
        for pattern in [#""photoUrl"\s*:\s*"([^"]+)""#, #""srcNoMark"\s*:\s*"([^"]+)""#] {
            for raw in TextUtil.matches(pattern, in: html) {
                let cleaned = raw.replacingOccurrences(of: "\\u0026", with: "&")
                                 .replacingOccurrences(of: "\\/", with: "/")
                if let u = URL(string: cleaned) {
                    found.append(MediaSource(url: u, referer: "https://www.kuaishou.com/",
                                             userAgent: UA.pc, qualityLabel: "无水印",
                                             width: 0, height: 0))
                }
            }
        }
        guard let first = found.first else {
            throw ResolveError.parsing("快手接口有风控，需要在设置里填 Cookie（或用电脑版上传）")
        }
        info.video = first
        info.watermarkFree = true
        return info
    }

    // MARK: - 通用

    private func resolveGeneric(_ url: URL) async throws -> VideoInfo {
        var info = VideoInfo(platform: .generic)
        let (html, finalURL) = try await HTTP.shared.text(url: url, headers: ["User-Agent": UA.pc])
        info.title = TextUtil.firstMatch(#"<title>(.*?)</title>"#, in: html) ?? ""

        var candidates: [MediaSource] = []
        let patterns = [#"https?://[^\s"'\\<>]+?\.m3u8[^\s"'\\<>]*"#,
                        #"https?://[^\s"'\\<>]+?\.mp4[^\s"'\\<>]*"#]
        for p in patterns {
            for raw in TextUtil.matches(p, in: html) {
                let cleaned = raw.replacingOccurrences(of: "\\u0026", with: "&")
                                 .replacingOccurrences(of: "\\/", with: "/")
                if let u = URL(string: cleaned) {
                    candidates.append(MediaSource(
                        url: u, referer: finalURL.absoluteString, userAgent: UA.pc,
                        qualityLabel: cleaned.contains(".m3u8") ? "HLS" : "MP4",
                        width: 0, height: 0,
                        kind: cleaned.contains(".m3u8") ? .hls : .video))
                }
            }
        }
        guard let best = candidates.first else { throw ResolveError.noStream }
        info.video = best
        return info
    }
}

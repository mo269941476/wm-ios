import SwiftUI

// MARK: - 配色（跟网页版/电脑端同一套）

private enum Palette {
    static let pink = Color(red: 0.957, green: 0.357, blue: 0.494)
    static let violet = Color(red: 0.545, green: 0.361, blue: 0.965)
    static let cyan = Color(red: 0, green: 0.737, blue: 0.949)
    static let bg = Color(red: 0.027, green: 0.027, blue: 0.039)
    static let card = Color.white.opacity(0.045)
    static let line = Color.white.opacity(0.085)
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                background
                ScrollView {
                    VStack(spacing: 12) {
                        brandHeader
                        inputCard
                        if let info = model.info { resultCard(info) }
                        if model.busy || model.progress > 0 { progressCard }
                        if let err = model.errorText { errorCard(err) }
                        asrCard
                        tipCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 40)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
                    }
                }
            }
            .sheet(isPresented: $showSettings) { settingsSheet }
            .overlay(alignment: .bottom) { toastView }
        }
    }

    // MARK: 背景

    private var background: some View {
        ZStack {
            Palette.bg
            RadialGradient(colors: [Palette.pink.opacity(0.16), .clear],
                           center: .topLeading, startRadius: 8, endRadius: 420)
            RadialGradient(colors: [Palette.violet.opacity(0.18), .clear],
                           center: .topTrailing, startRadius: 8, endRadius: 460)
        }
        .ignoresSafeArea()
    }

    // MARK: 品牌头

    private var brandHeader: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(Color.green).frame(width: 5, height: 5)
                    Text("联系微信：")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    + Text("weixinmojian")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.white.opacity(0.05), in: Capsule())
                .overlay(Capsule().stroke(Palette.line, lineWidth: 1))

                Spacer()

                Text("v2.0")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 13) {
                appIcon(size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("无损去水印转文档")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text("链接去水印 · 音视频转文字")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
        }
        .padding(.top, 4)
    }

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let ui = UIImage(named: "AppIcon") {
                Image(uiImage: ui).resizable()
            } else {
                RoundedRectangle(cornerRadius: size * 0.24)
                    .fill(LinearGradient(colors: [Palette.pink, Palette.violet],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Image(systemName: "drop.fill")
                        .font(.system(size: size * 0.42))
                        .foregroundColor(Palette.cyan))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
        .shadow(color: Palette.violet.opacity(0.4), radius: 14, y: 7)
    }

    // MARK: 输入

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text("粘贴分享链接")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("整段口令也行")
                    .font(.system(size: 11))
                    .foregroundColor(Color.secondary.opacity(0.7))
            }

            TextEditor(text: $model.input)
                .font(.system(size: 15))
                .frame(minHeight: 92)
                .scrollContentBackground(.hidden)
                .padding(9)
                .background(Color.black.opacity(0.32))
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13)
                    .stroke(Palette.line, lineWidth: 1))
                .overlay(alignment: .topLeading) {
                    if model.input.isEmpty {
                        Text("抖音 / 快手 / 小红书 / B站 / 红果，链接贴进来")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary.opacity(0.65))
                            .padding(.horizontal, 14).padding(.vertical, 17)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 8) {
                if !model.input.isEmpty {
                    Text(model.detected.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                Spacer()
                Button {
                    Task { await model.parse() }
                } label: {
                    HStack(spacing: 6) {
                        if model.busy { ProgressView().controlSize(.small) }
                        Text(model.busy ? "处理中" : "解析")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(minWidth: 86)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.pink)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(model.busy || model.input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(15)
        .background(cardBackground)
    }

    // MARK: 结果

    private func resultCard(_ info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(info.platform.displayName)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Color.green.opacity(0.18), in: Capsule())
                    .foregroundColor(.green)
                Spacer()
                if info.watermarkFree {
                    Text("原生无水印")
                        .font(.system(size: 11))
                        .foregroundColor(.green)
                }
            }

            if !info.title.isEmpty {
                Text(info.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !info.author.isEmpty {
                Text("@\(info.author)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 14) {
                if let v = info.video, v.width > 0 {
                    Label("\(v.width)×\(v.height)", systemImage: "rectangle.on.rectangle")
                }
                if info.duration > 0 {
                    Label(String(format: "%.0f 秒", info.duration), systemImage: "clock")
                }
                if info.audio != nil {
                    Label("含音轨", systemImage: "waveform")
                }
            }
            .font(.system(size: 11.5))
            .foregroundColor(.secondary)

            ForEach(info.notes, id: \.self) { n in
                Text("· \(n)").font(.system(size: 11)).foregroundColor(.secondary)
            }

            Button {
                Task { await model.downloadAndSave() }
            } label: {
                Label("下载并保存到相册", systemImage: "square.and.arrow.down")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.pink)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .disabled(model.busy)
        }
        .padding(15)
        .background(cardBackground)
    }

    // MARK: 进度

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: model.progress)
                .tint(Palette.pink)
            HStack {
                Text(model.status).font(.system(size: 12)).foregroundColor(.secondary)
                Spacer()
                Text("\(Int(model.progress * 100))%")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Palette.pink)
            }
        }
        .padding(15)
        .background(cardBackground)
    }

    private func errorCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 13))
            Text(text)
                .font(.system(size: 12.5))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(14)
        .background(Color.orange.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 13))
    }

    // MARK: 转文字入口

    private var asrCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "text.quote")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Palette.cyan)
                Text("音视频转文字")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            Text("转文字要跑本地语音模型（约 250MB、很吃 CPU），手机端放在网页版里。电脑上双击程序，或填一个网页版地址，手机浏览器也能直接用。")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.webAppURL.isEmpty {
                Button {
                    showSettings = true
                } label: {
                    Text("填网页版地址")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .clipShape(Capsule())
            } else if let u = URL(string: model.webAppURL) {
                Link(destination: u) {
                    HStack(spacing: 5) {
                        Text("打开网页版转文字")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.cyan.opacity(0.85))
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(cardBackground)
    }

    // MARK: 说明

    private var tipCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("怎么用").font(.system(size: 12.5, weight: .semibold))
            tip("① 在抖音/B站/小红书点「分享 → 复制链接」，整段粘进来")
            tip("② 点解析，确认标题和分辨率")
            tip("③ 点「下载并保存到相册」，直接进「照片」")
            tip("B 站 1080P 以上要登录 Cookie（右上角设置里填 SESSDATA）")
            tip("快手有风控，失败时填整行 Cookie，或改用电脑版")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(cardBackground)
    }

    private func tip(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 11.5))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 设置

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("SESSDATA=xxx; did=web_xxx; …",
                              text: $model.cookie, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("平台 Cookie（可选）")
                } footer: {
                    Text("B 站填 SESSDATA 解锁 1080P/4K；快手/小红书触发风控时填整行。\n获取：电脑浏览器登录后 F12 → Application → Cookies → 复制。")
                }

                Section {
                    TextField("http://192.168.1.10:8765/ 或 https://wm.你的域名.com/",
                              text: $model.webAppURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("网页版地址（转文字用）")
                } footer: {
                    Text("电脑上运行程序后，界面顶部会显示一个 http://192.168.x.x:8765/ 的地址；手机和电脑连同一个 WiFi 时填它就能用。要发给别人用，见电脑端「公网部署」说明。")
                }

                Section {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("2.0 · 正式版").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("联系微信")
                        Spacer()
                        Text("weixinmojian").foregroundColor(.secondary)
                    }
                } header: {
                    Text("关于")
                } footer: {
                    Text("本地运行，不上传任何东西。链接解析与转文字都在你自己的电脑/手机上完成。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettings = false }
                }
            }
        }
    }

    // MARK: 杂项

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Palette.card)
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(Palette.line, lineWidth: 1))
    }

    @ViewBuilder
    private var toastView: some View {
        if let t = model.toast {
            Text(t)
                .font(.system(size: 13))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 30)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task {
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    withAnimation { model.toast = nil }
                }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppModel())
}

把这个文件夹里的东西全部拖到 GitHub 就能编译出 ipa
================================================

一、先看清楚这是什么

  这是一个 iOS 原生 App 的源码。装到 iPhone 上之后：
    · 粘贴抖音/快手/小红书/B站的分享链接
    · 解析出无水印直链
    · 下载、自动存进相册

  关键点：**解析是在手机本地做的，用的是手机自己的网络**，
  不经过任何服务器。所以不会被平台封 IP——这也是为什么
  云端方案全失败、只有这条能走通。

二、你需要准备

  · 一个 GitHub 账号（免费，邮箱注册，2 分钟）
  · 一个 iPhone（iOS 16 以上）
  · 一台 Windows 电脑（就在用这台）
  · 免费 Apple ID（就是你的 iCloud 账号，不用花钱）

  不需要：Mac、开发者账号、信用卡。

三、六步走完

  【1】建仓库
      打开 https://github.com/new
      Repository name 随便填，比如  wm-app
      选 Private（私有，别人看不到）
      点 Create repository

  【2】上传文件
      新仓库页面会显示 "uploading an existing file" 的链接，点它
      （或者直接访问 https://github.com/你的用户名/wm-app/upload/main）
      
      打开本文件夹，Ctrl+A 全选，把下面这些东西一起拖进网页的虚线框：
        project.yml
        WatermarkApp          （文件夹）
        .github               （文件夹，可能要开「显示隐藏文件」才看得到）
        README.md
      
      等进度条走完，点最下面的绿色 Commit changes

  【3】跑编译
      仓库顶部点 Actions
      左边选 build-unsighed-ipa
      右边点 Run workflow → 再点绿色的 Run workflow
      等 3-5 分钟（转圈结束变成绿色勾）

  【4】下载 ipa
      点进那次绿色勾的运行记录
      滚到最下面 Artifacts 那一块
      点 WatermarkApp-ipa 下载，得到一个 zip，解压出 WatermarkApp.ipa

  【5】装进手机
      下载 Sideloadly：https://sideloadly.io/
      装好后打开，数据线连上 iPhone
      IPA 那一栏选刚下载的 WatermarkApp.ipa
      Apple ID 那一栏填你的 iCloud 邮箱
      点 Start，按提示输密码
      
      iPhone 上要去「设置 → 通用 → VPN与设备管理 → 开发者App」
      点你的 Apple ID，选「信任」

  【6】打开用
      回桌面，图标叫 WatermarkApp（或者你改的名字）
      点开，粘贴链接，点解析，点「下载并保存到相册」

四、可能会遇到的问题

  Q: Actions 里没有 build-unsighed-ipa 这个 workflow？
  A: .github 文件夹没上传上去。它是隐藏文件夹，Windows 资源管理器里
     要先在「查看」里勾上「隐藏的项目」才能看到。重新上传一次。

  Q: 编译报红（failed）？
  A: 点进去看哪一行报错，把那几行红字发给我，我改完你再重新传一次。
     这是我没法在本机验证的部分（Windows 上没有 Xcode）。

  Q: Sideloadly 报错装不上？
  A: 常见原因：
     · iPhone 没开「开发者模式」（iOS 16+：设置 → 隐私与安全性 → 开发者模式）
     · Apple ID 开了两步验证，要用「App 专用密码」
       （appleid.apple.com → 登录 → App 专用密码 → 生成一个，填到 Sideloadly）

  Q: 装完 7 天后打不开了？
  A: 免费 Apple ID 签名只有 7 天。到期后：
     · 手机连电脑，Sideloadly 里重新 Start 一次
     · 或者重跑一次 Actions 下载新 ipa 再装

  Q: 发给别人能用吗？
  A: 能，但对方也要自己走一遍【5】（用自己的 Apple ID 签名）。
     免费账号的 App 不能直接分享安装包给他人用。

五、这个 App 能做什么、不能做什么

  能做：
    ✅ 抖音 无水印直链（playwm 换 play，挑最高码率）
    ✅ B 站 DASH 音视频下载 + 无损合并
    ✅ 小红书
    ✅ 快手（要填 Cookie）
    ✅ 一键存到相册

  不能做：
    ❌ 本地视频去水印（iOS 上没有 OpenCV 的 inpaint，要 Metal 逐帧修补，没做）
    ❌ 转文字（245MB 模型 + 手机 CPU，不现实）
    这两条只能用电脑版。

联系微信：weixinmojian

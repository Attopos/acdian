# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.1**（本机 Mac 已安装最新多通道分享剪藏 + 顶部 TL;DR 版；iOS / iPadOS 已通过含 App Group 的全量编译校验，TestFlight 待发新 Build）。
- **端侧异步抓取 + 轻量顶部 TL;DR 管线**：新增跨端纯 Swift 引擎 `ShareClipPipeline.swift` 与 `AIScenario.shareTLDR`（默认 120 字硬上限、仅抓核心问题、低温 `0.2`、`max_tokens: 280`，自动路由轻量非推理快模型并在 DeepSeek 失败时自动回退 Gemini），输出直接落文章顶部 `> [!tldr] TL;DR` 块。
- **微信与分享扩展真后台接力（Mac 休眠可用）**：`ACdianShare` 秒写 `wandering-wondering/` 占位页并通过 App Group `group.com.acdian.reader` + 后台 `URLSession`（附快完成 HTML 暂存防丢）静默唤醒 iOS 主 App 完成公众号正文清洗、并发下图与顶部 TL;DR；除 EPUB/PDF 书籍外，分享的 `.md` / `.txt` / 文本均自动生成顶部 TL;DR，并配 `BGProcessingTask` 与 Mac/iOS 前台多端接力兜底。
- **全端统一分享/剪藏入口**：macOS 新增 `⇧⌘V` 快捷剪藏浮层（自动预填剪贴板 URL、选目标模块）、顶栏快捷按钮、窗口/Dock 拖放与 `acdian://clip?url=...`；iOS/iPadOS 同步接入 `IOSQuickClipSheet` 与 `acdian://clip`。

## 下一步

- 可直接发一版 TestFlight（`1.10.1 Build 2` 或 `1.10.2`）在 iPhone 上用微信分享实测后台静默抓取 + 顶部 `> [!tldr]` 体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.1**（本机 Mac 已安装最新无摩擦剪藏 + 顶部 TL;DR 版；iOS / iPadOS 全量编译校验通过，含 App Group `group.com.acdian.reader`）。
- **端侧异步抓取 + 轻量顶部 TL;DR 管线**：跨端纯 Swift 引擎 `ShareClipPipeline.swift` + `AIScenario.shareTLDR`（180–260 字高密度、按「动因→关键机制/过程→结果」展开且保留关键事实、低温 `0.2`、`max_tokens: 520`、输入 8,500 字，自动路由轻量快模型并支持 DeepSeek→Gemini 自动回退），直落顶部 `> [!tldr] TL;DR` 块。
- **微信分享真后台接力（Mac 休眠可用）**：`ACdianShare` 秒写占位页并通过 App Group + 后台 `URLSession`（兼顾快完成暂存与 `BGProcessingTask`）静默唤醒主 App 清洗公众号正文、并发下图与生成顶部 TL;DR；除 EPUB/PDF 书籍外所有分享内容均自动生成顶部 TL;DR。
- **全端零摩擦剪藏入口**：macOS 支持 **模块首页直接 `⌘V` 盲贴剪藏**、**切回窗口自动嗅探新链接纸条**、`⇧⌘V` 浮层、顶栏按钮、窗口/Dock 拖放与 `acdian://clip`；iOS/iPadOS 同步支持系统分享、零弹窗剪贴板嗅探条（`PasteButton`）、`IOSQuickClipSheet` 与 `acdian://clip`。

## 下一步

- 实际体验 Mac 左窗 `Copy Link → 切窗点纸条 / ⌘V` 剪藏微信文章，确认顺手后可发 TestFlight `1.10.1 Build 2` 到 iPhone 实测。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

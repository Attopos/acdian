# 状态

更新：2026-12-20

## 现在

Mac 和 iOS / iPadOS 版 **1.9.5**（TestFlight 最新已上传 **1.9.5 Build 1**）。
- **iOS 书库返回、EPUB 导入、Spotify 下拉搜索与系统分享**：移除 `IOSCompactWorkspace` 顶部 44pt 拦截层；书库改用独立 `UIDocumentPickerViewController(..., asCopy: true)` + 后台 `NSFileCoordinator` 协调复制；移除 iOS 书库底部 `.searchable`，主界面与书库统一改为 Spotify 风格下拉滑出式搜索栏（贴合黑粉编辑部视觉）；主 App 已接入 `CFBundleDocumentTypes` + `.onOpenURL` 支持从微信/文件「用 ACdian 打开」，`ACdianShare`（`com.acdian.reader.share`）已写好并编译通过，暂未嵌入以待 Xcode 登录 Apple ID 签发其 iCloud 描述文件。
- **全端设置页与信息呈现极简重构**：Mac 单栏 3 Tab 卡片设置、iOS 原生 `.insetGrouped` 设置、官方 DeepSeek/Gemini 矢量标、全栈语言统一、Reader 书摘移入 `wandering-wondering/Reader`。
- **AI 安全与防连点**：Gemini 改走 `x-goog-api-key` 请求头；`AIKeychain` 跨端同步；语音按钮节流与全端 AI 并发锁。
- **Flash Card 语音录入与 EPUB 微内核**：点按录/停语音直接以正文作标题、Gemini 原生 `.m4a` 转写、`b1:` 指纹主键、三章滑动窗口、`TieredSearchEngine` 与旧笔记盲盒。

## 下一步

- 在 iPhone 上验收书库返回、EPUB 导入、Spotify 下拉搜索与文件/微信「用 ACdian 打开」；登录 Xcode Apple ID 后恢复 `project.yml` 中 `ACdianShare` 嵌入即可启用完整 Share Extension。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- `ACdianShare` 使用 `iCloud.com.acdian.reader` 容器，首次嵌入签名需 Xcode 已登录 Apple ID。

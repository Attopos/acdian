# 状态

更新：2026-12-20

## 现在

Mac 和 iOS / iPadOS 版 **1.9.5**（TestFlight 最新已上传 **1.9.5 Build 1**）。
- **iOS 书库返回、EPUB 导入与系统分享接入**：移除 `IOSCompactWorkspace` 顶部 44pt 拦截导航栏点击的 `.overlay`（修复 Library 返回键与 `+` 按钮失效）；iOS 书库改用独立 `UIDocumentPickerViewController(..., asCopy: true)` + 后台 `NSFileCoordinator` 协调复制（解决嵌套 `.fileImporter` 冲突与卡死/静默失败）；主 App 新增 `CFBundleDocumentTypes` + `.onOpenURL` 支持「用 ACdian 打开」，并新增 `ACdianShare` Share Extension（`com.acdian.reader.share`）支持从微信/文件/Safari 直接分享书籍、文档、图片与链接入库。
- **全端设置页与信息呈现极简重构**：Mac 单栏 3 Tab 卡片设置、iOS 原生 `.insetGrouped` 设置、官方 DeepSeek/Gemini 矢量标、全栈语言统一、Reader 书摘移入 `wandering-wondering/Reader`。
- **AI 安全与防连点**：Gemini 改走 `x-goog-api-key` 请求头；`AIKeychain` 跨端同步；语音按钮节流与全端 AI 并发锁。
- **Flash Card 语音录入、全局下拉搜索与 EPUB 微内核**：点按录/停语音直接以正文作标题、Gemini 原生 `.m4a` 转写、`b1:` 指纹主键、三章滑动窗口、`TieredSearchEngine` 与旧笔记盲盒。

## 下一步

- 在本机 Xcode（Settings → Accounts）登录 Apple Developer 账号，为 `com.acdian.reader.share` 自动生成含 `iCloud.com.acdian.reader` 权限的描述文件后，执行 `./ios-build.sh` 装真机验收并按需发 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- `ACdianShare` 使用 `iCloud.com.acdian.reader` 容器，首次签名需 Xcode 已登录 Apple ID 或在开发者后台为 `com.acdian.reader.share` 绑定该 iCloud 容器。

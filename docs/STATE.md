# 状态

更新：2026-12-20

## 现在

Mac 和 iOS / iPadOS 版 **1.9.5**（TestFlight 最新已上传 **1.9.5 Build 1**）。
- **iOS Share Extension（`ACdianShare`）与「用 ACdian 打开」全量上线**：主 App 配置 `CFBundleDocumentTypes` + `.onOpenURL`，同时嵌入原生 `ACdianShare`（`com.acdian.reader.share` + `iCloud.com.acdian.reader`），已装入真机；支持从微信/文件/Safari 系统分享面板一键把 EPUB/PDF 直入 `Attachments/books/`、把文章链接/文本/Markdown/图片写入 `wandering-wondering/`（纯动效浮窗自动完成收起）。
- **iOS 书库、搜索与语音按钮优化**：移除 44pt 拦截层修复返回键与 `+`；书库改用 `UIDocumentPickerViewController(..., asCopy: true)` + 后台 `NSFileCoordinator` 与呼吸占位导入动效；主界面与书库统一改为原地平滑撑开的 Spotify 风格下拉搜索栏；书库、素材/贴纸库、垃圾桶及阅读器自动隐藏语音悬浮按钮。
- **全端设置页与信息呈现极简重构**：Mac 单栏 3 Tab 卡片设置、iOS 原生 `.insetGrouped` 设置、官方 DeepSeek/Gemini 矢量标、全栈语言统一、Reader 书摘移入 `wandering-wondering/Reader`。
- **AI 安全与防连点**：Gemini 改走 `x-goog-api-key` 请求头；`AIKeychain` 跨端同步；语音按钮节流与全端 AI 并发锁。

## 下一步

- 在 iPhone 上实测从微信、文件 App 和 Safari 分享到 ACdian；确认无误后按需升版发 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

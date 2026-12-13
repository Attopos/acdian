# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.9.0**（Apple Books 级书库与 EPUB 阅读器全端落地，iOS 1.9.0 Build 1 已发 TestFlight）。
- **独立书架页与 Apple Books 级 `.epub` 阅读器（Mac + iPhone + iPad）**：
  - 书籍、高亮（`.acdian-highlights.json` + `<书名> · 书摘.md`）、自定义书名（`.acdian-book-titles.json`）与阅读进度（`.acdian-reading-progress.json`）全量存于 `Attachments/books/` 随 iCloud 同步；纯 Swift `Compression` 解压（`EPUBZipArchive.swift`）零外部依赖。
  - 整书统一流连续页码、默认暖羊皮纸与石板蓝标题/微加粗字重、无常驻顶栏全屏铺纸、悬停浮现左右胶囊与隐藏红绿灯、燕尾书签丝带进度条、两层 `Themes & Settings → Customize Theme` 面板、Apple Books 悬浮 `Highlights & Notes` 上下文列表，以及 **Metal 120Hz 圆柱纸张卷曲着色器**。
  - 书架 5 列均匀分布、满行自动换行、支持双击原地改书名；手机端去掉木质横板条并支持原生 120Hz 拇指跟手揭页与惯性翻页。
- **全 App 会话状态持久化**（`AppModel.swift`、`AcdianApp.swift`、`EditorRoot.swift`）：持久化当前场景（书库/垃圾桶/模块主页/打开页）、全部标签页与光标滚动位置、分屏状态、反向链接开关与 Mac 窗口尺寸位置；已彻底移除 `⌘P` 命令面板。

## 下一步

- 按需推送包含最新书架/两层主题面板/书签丝带/进度同步与状态持久化的 iOS **1.9.0 Build 2** 到 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

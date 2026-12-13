# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 首页滚动与贴纸交互全链路原生化（2026-12-13，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/StickerStore.swift`）：`BookScrollState` 取消 `fraction`/`offsetY` 的逐帧 `@Published`，改由直接监听回调驱动原生 `CALayer` 图书花边滚动条（`BookScrollbarTrackView`）；`StickySubtagRailOverlay` 仅在跨章节或顶距变化时更新；贴纸画布改为单层 CoreAnimation `CALayer` + `shouldRasterize` 缓存，滚动与拖动全程零 SwiftUI 逐帧重排。
- 页面光标与纯日期 frontmatter 修复（2026-12-13，`Resources/live-editor.js`）：纯 `date` frontmatter 始终折叠为右上角邮戳，统一修正打开页面、恢复会话、标题与正文互跳、回顶及 `Backspace` 在 frontmatter 边界的光标落点。
- 全局搜索性能、分组区分、静默刷新与回车修复（2026-12-13，`Sources/AppModel.swift`、`Sources/QuickJump.swift`、`Sources/CommandPalette.swift`、`Sources/Localization.swift`）：异步搜索 + 防抖 + `LazyVStack`、分区展示「标题匹配」与「正文提到」、静默发现磁盘新增文件、`PaletteKeyHandler` 接管回车与方向键。

## 下一步

- 在 ACdian Mac 端核验 CS 首页滚动顺滑度、贴纸拖动与 `⇧⌘F` 搜索体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

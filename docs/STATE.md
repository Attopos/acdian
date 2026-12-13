# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 全局性能排查与热路径优化（2026-12-13，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/StickerStore.swift`、`Sources/AppModel.swift`、`Sources/CommandPalette.swift`、`Sources/QuickJump.swift`）：
  - 滚动与贴纸：`BookScrollState` 取消逐帧 `@Published`、原生 `CALayer` 图书花边滚动条、`StickySubtagRailOverlay` 仅跨章节/顶距变化时更新、贴纸画布原生 CoreAnimation `CALayer` + `shouldRasterize`、贴纸库缩略图 `.drawingGroup`。
  - 搜索与面板：`VaultSearchView` 异步搜索 + 标题/正文分区、`CommandPaletteView`（`⌘P`）与 `QuickJumpView`（`⌘O`）结果缓存 + `LazyVStack`、`paletteSearch` 先截断前 40 再按偏移窗口快速摘录、静默发现磁盘新增文件、`PaletteKeyHandler` 统一接管回车与方向键。
- 页面光标与纯日期 frontmatter 修复（2026-12-13，`Resources/live-editor.js`）：纯 `date` frontmatter 始终折叠为右上角邮戳，统一修正打开页面、恢复会话、标题与正文互跳、回顶及 `Backspace` 在 frontmatter 边界的光标落点。

## 下一步

- 在 ACdian Mac 端整体核验首页滚动、贴纸拖动、`⌘P` / `⌘O` / `⇧⌘F` 面板响应与纯日期页光标。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

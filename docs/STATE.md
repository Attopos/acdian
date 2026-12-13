# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 贴纸画布原生 CoreAnimation 重写（2026-12-13，`Sources/StickerStore.swift`）：将 `StickerCanvasItem` 改为单层 `NSView` + `CALayer`（`shouldRasterize` 纹理缓存、`CATransaction.setDisableActions(true)` 直接驱动 `mouseDragged` 位移/旋转/缩放），拖动与缩放旋转全程零 SwiftUI 重排，彻底消除卡顿。
- 页面光标与纯日期 frontmatter 修复（2026-12-13，`Resources/live-editor.js`）：纯 `date` frontmatter 始终折叠为右上角邮戳，统一修正打开页面、恢复会话、标题与正文互跳、回顶及 `Backspace` 在 frontmatter 边界的光标落点。
- 全局搜索性能、分组区分、静默刷新与回车修复（2026-12-13，`Sources/AppModel.swift`、`Sources/QuickJump.swift`、`Sources/CommandPalette.swift`、`Sources/Localization.swift`）：异步搜索 + 防抖 + `LazyVStack`、分区展示「标题匹配」与「正文提到」、静默发现磁盘新增文件、`PaletteKeyHandler` 接管回车与方向键。

## 下一步

- 在 ACdian Mac 端核验贴纸拖动/旋转/缩放顺滑度、纯日期页光标与 `⇧⌘F` 搜索体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

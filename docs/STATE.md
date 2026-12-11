# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 全局图书花边滚动条（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Resources/reader.css`）：首页与正文阅读/编辑器统一为精装书页边线 + 菱形花饰 + 随模块主题色着色的书签细丝滚动条（支持直接拖拽定位，内容未溢出时自动隐身）。
- 首页留白贴纸（Ex Libris）与自适应宽表（`Sources/StickerStore.swift`、`Resources/rich-table.js`、`Resources/live-editor.css`）：支持右键/`⌘P` 添加与编辑贴纸（严禁贴入中间正文与 `INDEX`、按留白宽度等比缩放、随页面滚动、异步 `512px` 降采样缓存）；4 列及以上表格居中扩展至 `115%`，超宽自动联动横向滚动。
- 全局共享唯一底层柔噪棉纸 `PaperSurface`（WebView 透明直透）、`50pt` 无 `NSToolbar` 微暗顶栏、左缘翻倍热区模块轮盘、模块主题色贯通选中/高亮、`⌘,` 玫瑰粉双栏设置弹窗、精简 `⌘P` 与三语覆盖均已落地。

## 下一步

- 在 ACdian Mac 端核验首页与正文页的图书花边滚动条、贴纸切换稳定性与 115% 宽表体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

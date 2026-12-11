# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 首页留白贴纸（Ex Libris）与增强棉纸肌理（2026-12-11，`Sources/StickerStore.swift`、`Sources/AppModel.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Sources/CommandPalette.swift`、`Sources/ContentView.swift`、`Resources/light.css`、`Resources/reader.css`）：增强全局暖棉纸纹理与纤维细点；新增「添加贴纸…」与「编辑贴纸」（`⌘P` 或首页空白右键唤起），图片自动存入 `Attachments/stickers/`、布局存于 `.acdian-stickers.json`；严格禁止贴入中间正文与 `INDEX` 索引区，支持自由拖拽、缩放、旋转、印章正片叠底与窄窗自动隐藏。
- 性能与全套 1.8.0 Mind Palace 体验：单层暖纸合成、Subtag 缓存、`50pt` 无 `NSToolbar` 顶栏、左缘悬停通透轮盘、模块主题色贯通选中/高亮、`⌘,` 玫瑰粉双栏设置弹窗、三语全覆盖、`ACMotion` 动效与富文本嵌套格式修复均已落地。

## 下一步

- 在 ACdian Mac 端体验首页右键或 `⌘P` 添加/编辑留白贴纸（拖拽、缩放、旋转、印章融合）与增强后的暖棉纸质感。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

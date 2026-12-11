# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 侧栏去搜索框、`⌘P` 统一搜索与弹窗在正文区居中（2026-12-11，`Sources/ContentView.swift`、`Sources/CommandPalette.swift`、`Sources/QuickJump.swift`、`Sources/AppModel.swift`、`Sources/Localization.swift`）：移除侧栏左上角搜索框，`⌘P` 统一检索页面/正文/`#标签`/命令，并让 `PaletteOverlay`（`⌘P`/`⌘O`/`⇧⌘F`）按侧栏宽度在右侧文章区域内居中。
- 批注外部热重载与 AI 回复轻量渲染（2026-12-11，`Sources/AppModel.swift`、`Sources/NativeViews.swift`、`Resources/comments.js`、`Resources/live-editor.js`、`Resources/live-editor.css`）：复用 `watchOpenPage` 监测 `.comments.json` 外部变更并无感热重载；支持 `@AI名称` 胶囊标识与轻量 Markdown 渲染。
- 侧栏目录树层级缩进修复、模块首页去副标题行、行内数学公式修复、阅读器与工作台书刊化改版均已落地。

## 下一步

- 在 ACdian Mac 端核验无侧栏搜索框布局、`⌘P` 统一搜索与弹窗居中、批注热重载与 `@AI名称` 轻量渲染；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

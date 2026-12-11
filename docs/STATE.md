# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 独立居中双栏设置弹窗与 `⌘,` 快捷键（2026-12-11，`Sources/ContentView.swift`、`Sources/AcdianApp.swift`）：将设置改为 `680×450pt` 居中暖纸双栏浮窗（左栏分类导航：通用 / AI / 存储与同步 / 快捷键，右栏展开详情，支持 `⌘,` 与右上角齿轮唤起、`Esc`/点外部关闭）。
- 模块级主题强调色联动（`Sources/ModuleViews.swift`、`Sources/ContentView.swift`、`Sources/NativeViews.swift`、`Sources/SplitView.swift`、`Resources/*.css`）：每个模块的主题色自动贯通左缘 `INDEX`、标签页底线、命令面板描边，以及正文选中底色、荧光笔高亮、光标与列表圆点。
- 左缘悬停通透轮盘 `ModuleWheelOverlay`、富文本嵌套格式切换修复（杜绝 `****` 叠加与保留 `___+` 填空下划线）、`50pt` 无 `NSToolbar` 顶栏、`ACMotion` 动效与画册目录排版均已落地。

## 下一步

- 在 ACdian Mac 端核验 `⌘,` 独立设置弹窗各分栏交互；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

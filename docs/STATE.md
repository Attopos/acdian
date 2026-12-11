# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 模块级主题强调色联动（2026-12-11，`Sources/ModuleViews.swift`、`Sources/ContentView.swift`、`Sources/WorkspaceView.swift`、`Sources/QuickJump.swift`、`Sources/NativeViews.swift`、`Sources/SplitView.swift`、`Resources/reader.css`、`Resources/light.css`、`Resources/live-editor.css`）：每个模块的主题色自动贯通该模块内所有强调色——左缘 `INDEX` 选中线、文章悬停圆点、标签页底线、命令面板描边，以及正文阅读/编辑器的选中底色、荧光笔高亮、光标、链接与列表圆点（按 `color-mix` 自动衍生柔和高亮）。
- 左缘悬停通透轮盘 `ModuleWheelOverlay`：等垂直步距圆弧排布、支持窗口自适应与超出分页，选中态随模块主题色。
- 富文本嵌套格式切换修复（杜绝 `****` 叠加、保留 `___+` 填空下划线）、`50pt` 无 `NSToolbar` 顶栏、`ACMotion` 动效、画册目录排版与 `#F8F5EE` 暖纸肌理均已落地。

## 下一步

- 在 ACdian Mac 端切换 `Design`、`Teaching`、`Arena`、`CS` 与 `wandering-wondering` 核验各模块专属主题强调色与高亮效果；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

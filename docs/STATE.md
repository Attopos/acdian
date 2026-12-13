# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 全局搜索性能、分组区分、静默刷新与回车修复（2026-12-13，`Sources/AppModel.swift`、`Sources/QuickJump.swift`、`Sources/CommandPalette.swift`、`Sources/Localization.swift`）：`VaultSearchView` 改为后台异步搜索 + 35ms 防抖 + `LazyVStack` + 偏移窗口快速摘录，并明确分区展示「标题匹配」（主题色图标/左侧色条/加粗高亮）与「正文提到」（中性图标/弱化标题/正文高亮）；切回 App 或打开搜索/跳转/命令面板时后台静默比对磁盘新增文件；用 `PaletteKeyHandler`（兼容中文输入法 `hasMarkedText`）接管回车、上下方向键与 Esc。
- 全局图书花边滚动条（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Resources/reader.css`）：首页与正文阅读/编辑器统一为精装书页边线 + 菱形花饰 + 随模块主题色着色的书签细丝滚动条。
- 首页留白贴纸（Ex Libris）、自适应 115% 宽表、`PaperSurface` 柔噪棉纸、左缘模块轮盘与 `⌘,` 双栏设置弹窗均已落地。

## 下一步

- 在 ACdian Mac 端核验 `⇧⌘F` 搜索流畅度、外部新写入文件的即时检出与回车直达。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

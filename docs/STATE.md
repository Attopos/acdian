# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 页面光标与纯日期 frontmatter 修复（2026-12-13，`Resources/live-editor.js`）：纯 `date` frontmatter 始终折叠为右上角日期邮戳，不再因初始光标落在偏移 `0` 而误展多余日期框；统一修正打开页面、恢复会话、标题与正文互跳、回顶及 `Backspace` 在 frontmatter 边界的光标落点。
- 全局搜索性能、分组区分、静默刷新与回车修复（2026-12-13，`Sources/AppModel.swift`、`Sources/QuickJump.swift`、`Sources/CommandPalette.swift`、`Sources/Localization.swift`）：`VaultSearchView` 改为后台异步搜索 + 35ms 防抖 + `LazyVStack` + 偏移窗口快速摘录，分区展示「标题匹配」与「正文提到」；切回 App 或打开面板时静默刷新磁盘新增文件；`PaletteKeyHandler` 接管回车、方向键与 Esc。
- 全局图书花边滚动条、首页留白贴纸（Ex Libris）、自适应 115% 宽表、`PaperSurface` 柔噪棉纸、左缘模块轮盘与 `⌘,` 双栏设置弹窗均已落地。

## 下一步

- 在 ACdian Mac 端核验纯日期 frontmatter 页面的初始光标与标题/正文切换，以及 `⇧⌘F` 搜索分组与流畅度。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

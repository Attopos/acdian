# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 全局暖纸质感背景 & 移除 Design 画布首页（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`iOS/ReaderApp.swift`）：移除 `.acdian-modules.json` 中 Design 的路线图画布 `home` 绑定（回归单列目录首页）；全局浅色底色微暖至 `#F8F5EE` 并叠加低噪点纸纹平铺（SwiftUI `PaperSurface` + WebView `--paper-grain`），首页、工作台与正文阅读/编辑统一纸质触感。
- 首页 Subtag 横向整合筛选（`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`）：移除列表右侧重复 Subtag 列，改为标题下方横向筛选条；纯标题行仅在「全部」视图悬停时淡显所属 Subtag。
- 无侧栏纯纸面架构（`38pt` `.unifiedCompact` 顶栏与红绿灯齐平、`⌘N` 新建）、AI Key 本机 `0600` 文件存储、玫瑰粉和谐三色板与 `0.5px` 留白、`900px` 正文宽度、`⌘L`/`⌘E` 批注与 DeepSeek 问答均已落地。

## 下一步

- 在 ACdian Mac 端核验 Design 单列首页与全局暖纸纹理质感；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

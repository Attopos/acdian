# 状态

更新：2026-12-08

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 跳转与加载性能优化（`Sources/VaultCore.swift`、`Sources/AppModel.swift`、`Resources/live-editor.js`、`iOS/`）：本地已下载文件直读绕过 `NSFileCoordinator` IPC；Mac/iPad 命中 `searchCache` 零延迟同步开页，仅在 `indexGeneration` 变化时同步全库 `files`；底部状态栏改用 O(1) `linkedBacklinkCount` 避免切页扫库；编辑器增加 8 页路径级 `EditorState` 缓存与长文视口裁剪解析；iPhone 端 `WKWebView` 改为 2 实例池回收复用、引入 16MB `NSCache` 并在首帧同步加载小文件消除加载闪烁。
- 知识网络闭环（`Sources/BacklinksView.swift`、`Sources/VaultCore.swift`）：支持反向链接与未链接提及抽屉（`⇧⌘B`）、失效链接虚线标注与点击建页、`[[页面#小节]]` 补全、`![[笔记#小节]]` 嵌入卡片及改名/移动全库自动重写链接。
- 版式与效率中枢（`Sources/CommandPalette.swift`、`Resources/rich-table.js`）：支持 `⌘P` 全局命令面板、模板引擎、`> [!columns]` 多栏并排、表格对齐/四向插入/HTML+TSV 粘贴/6+ 列横向滚动、`⌘D` 块复制、`⌘+`/`⌘-`/`⌘0` 缩放、`⌥⌘W` 宽版页面与统一标签筛选。
- 模块首页与工作台（`Sources/WorkspaceView.swift`、`Sources/JDReferenceDrawer.swift`）：`.acdian` 模块首页、原生 JD 对照抽屉与 CS/Design 路线图常驻渲染。

## 下一步

- 在 TestFlight 真机验证 iPhone / iPad 的切页流畅度、WebView 复用与 `![[笔记#小节]]` 嵌入表现；页面历史坏链接按需清理。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；Swift 测试编译 `ModuleTests` 需带上 `Sources/Workspace.swift` 等核心文件，`project.yml` 已同步补齐 `Sources/Workspace.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

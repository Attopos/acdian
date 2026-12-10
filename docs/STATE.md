# 状态

更新：2026-12-10

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 待办项勾选自动折叠（2026-12-10，`Resources/rich-text.js`、`Resources/live-editor.js`、`Resources/live-editor.css`）：带缩进子内容的 `- [ ]` 任务项支持折叠，勾选为 `[x]` 时自动折叠仅留首行题干、取消勾选展开并保持内嵌 `> [!toggle]-` 折叠，重新打开页面时已勾选任务与缩进 `> [!toggle]-` 默认折叠。
- iPhone 主框架与工作台/对照抽屉双端对齐（2026-12-09，`iOS/ReaderApp.swift`、`iOS/EditorRoot.swift`、`iOS/WorkspaceScreen.swift`、`Sources/JDReferenceDrawer.swift`、`Sources/WorkspaceView.swift`）：iPhone 切入 `EditorRoot` 并修复窄屏底栏冲突；Mac/iOS 工作台对齐 Arena 新结构；`JDReferenceDrawer` 抽离共用 `RefDocItem.discover` 并在 iPad/iPhone 提供 `JD` / `HR Call` / `Intro` 对照。
- 代码复用与性能优化（`Sources/MarkdownKnowledge.swift`、`Sources/VaultCore.swift`、`Resources/live-editor.js`）：统一 `#` 锚点解析与标题提取；本地已下载文件直读、8 页 `EditorState` 缓存、长文视口裁剪解析与 iPhone `WKWebView` 2 实例池复用。
- 知识网络与排版中枢（`Sources/BacklinksView.swift`、`Sources/CommandPalette.swift`、`Resources/rich-table.js`）：反向链接与未链接提及（`⇧⌘B`）、`[[页面#小节]]` 补全、`![[笔记#小节]]` 嵌入、`⌘P` 命令面板、`> [!columns]` 多栏与表格增强。

## 下一步

- 在 TestFlight 真机验证 iPhone / iPad 的切页流畅度、WebView 复用与 `![[笔记#小节]]` 嵌入表现；页面历史坏链接按需清理。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；Swift 测试编译 `CoreTests`/`ModuleTests` 需带上 `Sources/MarkdownKnowledge.swift`（`project.yml` 已同步加入）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

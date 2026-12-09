# 状态

更新：2026-12-09

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- iPhone 主框架与工作台/对照抽屉双端对齐（2026-12-09，`iOS/ReaderApp.swift`、`iOS/EditorRoot.swift`、`iOS/WorkspaceScreen.swift`、`Sources/JDReferenceDrawer.swift`、`Sources/WorkspaceView.swift`）：iPhone 切入 `EditorRoot` 并修复 `List` + `.searchable` 与 `.safeAreaInset(edge:.bottom)` 冲突导致的界面悬浮与卡死（窄屏改为列表底部 Section 收纳垃圾桶与设置）；Mac/iOS 工作台对齐 Arena 新结构（`⌘F` 悬浮查找、关联链接检索、卡片日期显示）；`JDReferenceDrawer` 抽离共用 `RefDocItem.discover` 并在 iPad 侧边抽屉 / iPhone 底部弹层中提供 `JD` / `HR Call` / `Intro` 对照。
- 对照抽屉与工作台（2026-12-09，`Sources/JDReferenceDrawer.swift`、`Sources/ContentView.swift`、`Sources/WorkspaceView.swift`）：`JDReferenceDrawer` 支持同级/上级 `JD.md`、`HR Call.md` 与 `自我介绍.md`（`JD` / `HR Call` / `Intro`），支持抽屉内一键切换就地编辑并自动保存；抽屉关闭时在编辑区右上角显示胶囊，打开后直接切换至抽屉顶栏。
- 代码复用与瘦身（`Sources/MarkdownKnowledge.swift`、`Sources/ComponentBridge.swift`、`Sources/QuickJump.swift`、`iOS/`）：拆出 `MarkdownKnowledge` 独立文件并统一 `#` 锚点解析与标题提取；合并 `VaultIndex` 4 处目录树更新逻辑；`ComponentBridge` 统一双端 `interactive` 资源服务、导航策略与 JSON 序列化；抽象 Mac 端 `PaletteOverlay` 与 `Text.highlighted`；清理未用旧只读渲染器（`renderer.html`/`renderer.js`/`renderer-tests.cjs`）与死代码 `ReaderFiles.walk`。
- 跳转与加载性能优化（`Sources/VaultCore.swift`、`Sources/AppModel.swift`、`Resources/live-editor.js`、`iOS/`）：本地已下载文件直读绕过 `NSFileCoordinator` IPC；Mac/iPad 命中 `searchCache` 零延迟同步开页，仅在 `indexGeneration` 变化时同步全库 `files`；底部状态栏改用 O(1) `linkedBacklinkCount`；编辑器增加 8 页 `EditorState` 缓存与长文视口裁剪解析；iPhone 端 `WKWebView` 2 实例池复用与 16MB `NSCache`。
- 知识网络与排版中枢（`Sources/BacklinksView.swift`、`Sources/CommandPalette.swift`、`Resources/rich-table.js`）：支持反向链接与未链接提及（`⇧⌘B`）、失效链接虚线标注、`[[页面#小节]]` 补全、`![[笔记#小节]]` 嵌入、改名自动重写链接、`⌘P` 命令面板、模板、`> [!columns]` 多栏与表格增强。

## 下一步

- 在 TestFlight 真机验证 iPhone / iPad 的切页流畅度、WebView 复用与 `![[笔记#小节]]` 嵌入表现；页面历史坏链接按需清理。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；Swift 测试编译 `CoreTests`/`ModuleTests` 需带上 `Sources/MarkdownKnowledge.swift`（`project.yml` 已同步加入）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

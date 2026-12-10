# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 阅读器与工作台书刊化改版（2026-12-11，`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`Sources/ContentView.swift`、`Sources/WorkspaceView.swift`）：浅色画布调暖为 `#FAF9F6` 纸感底色，行内代码降噪为柔和炭灰，表格改为无竖线杂志三线表并放宽行高与标题留白；工作台首页由整行灰底列表升级为双栏阅读卡片网格与衬线大标题。
- 待办项勾选自动折叠（2026-12-10，`Resources/rich-text.js`、`Resources/live-editor.js`、`Resources/live-editor.css`）：带缩进子内容的 `- [ ]` 任务项支持勾选折叠并保持内嵌 `> [!toggle]-` 默认折叠。
- iPhone 主框架与工作台/对照抽屉双端对齐（2026-12-09，`iOS/ReaderApp.swift`、`iOS/EditorRoot.swift`、`iOS/WorkspaceScreen.swift`、`Sources/JDReferenceDrawer.swift`、`Sources/WorkspaceView.swift`）：iPhone 切入 `EditorRoot` 并提供 `JD` / `HR Call` / `Intro` 对照。
- 代码复用、性能优化与知识网络（`Sources/MarkdownKnowledge.swift`、`Sources/VaultCore.swift`、`Sources/BacklinksView.swift`、`Sources/CommandPalette.swift`、`Resources/rich-table.js`）：反向链接、`[[页面#小节]]`、`![[笔记#小节]]` 嵌入、`⌘P` 命令面板与长文视口优化。

## 下一步

- 在 ACdian Mac 端核验新阅读器排版与 CS 首页双栏卡片视觉表现；如需 iOS 同步暖纸色与三线表样式，可一并打 TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；Swift 测试编译 `CoreTests`/`ModuleTests` 需带上 `Sources/MarkdownKnowledge.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

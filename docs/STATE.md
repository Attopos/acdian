# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 侧栏搜索层级与降噪重构（2026-12-11，`Sources/ContentView.swift`）：搜索结果顶部增加 `全部 / 文件名 / 正文提到` 切换胶囊；标题命中改为高亮关键词的独立主卡片并去掉重复文件名路径；正文命中增加分割线、可折叠分组、清洗 Markdown 符号的单行摘要与顶层模块弱标，彻底拉开标题与正文命中的主次。
- 阅读器与工作台书刊化改版（2026-12-11，`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`Sources/ContentView.swift`、`Sources/WorkspaceView.swift`）：浅色画布改为 `#FAF9F6` 暖纸底，行内代码降噪为炭灰，表格改无竖线杂志三线表；工作台首页升级为衬线页头与双栏阅读卡片。
- 待办项勾选自动折叠（2026-12-10，`Resources/rich-text.js`、`Resources/live-editor.js`、`Resources/live-editor.css`）：带缩进子内容的 `- [ ]` 任务项支持勾选折叠并保持内嵌 `> [!toggle]-` 默认折叠。
- iPhone 主框架、对照抽屉与知识网络（`iOS/EditorRoot.swift`、`Sources/JDReferenceDrawer.swift`、`Sources/BacklinksView.swift`、`Sources/CommandPalette.swift`）：反向链接、`[[页面#小节]]`、`![[笔记#小节]]` 嵌入、`⌘P` 命令面板与三端对照抽屉。

## 下一步

- 在 ACdian Mac 端核验新版侧栏搜索区分度、阅读器排版与 CS 首页双栏卡片表现；如需 iOS 同步样式可打 TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；Swift 测试编译 `CoreTests`/`ModuleTests` 需带上 `Sources/MarkdownKnowledge.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

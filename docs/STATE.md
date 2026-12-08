# 状态

更新：2026-12-08

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 1）。
- 知识网络闭环（`Sources/VaultCore.swift`、`Sources/BacklinksView.swift`）：底部状态栏与 `⇧⌘B` 拉出反向链接与未链接提及抽屉（支持一键转为双链）；失效内链以虚线标出且点击自动建页；支持 `[[页面#小节]]` 补全、`![[笔记#小节]]` / `![[笔记^块]]` 行内嵌入卡片，以及改名/移动时全库自动同步重写链接（跳过只读模块与代码区）。
- 版式、表格与效率中枢（`Sources/CommandPalette.swift`、`Resources/rich-table.js`、`Resources/live-editor.js`）：新增 `⌘P` 全局命令面板与模板引擎（识别 `Templates/` 与 `*模板*.md`，支持 `{{date}}`/`{{title}}`/`{{module}}` 替换、草稿页快捷芯片与 `/模板`）；支持 `> [!columns]` 多栏并排布局、表格列对齐与四向插入、Excel/HTML/TSV 智能粘贴与 6+ 列超宽表横向同步滚动、`⌘D` 块复制、`⌘+`/`⌘-`/`⌘0` 字号缩放及 `⌥⌘W` 宽版页面；侧栏标签筛选统一聚合标题 `【标签】`、YAML `tags` 与正文 `#标签` 胶囊。
- 模块首页与工作台（`Sources/WorkspaceView.swift`、`Sources/JDReferenceDrawer.swift`）：`home` 指向 `.acdian` 组件时点进模块自动显示；存在同级或父级 `JD.md` 时右上角可拉出原生 JD 对照抽屉；CS / Design 知识路线图常驻缓存渲染。

## 下一步

- 页面里历史遗留坏链接可按需借助虚线标注逐一清理或点按建页；iPhone 新首页、Workspace、反向链接抽屉与命令面板的 iOS 端交互待真机对齐。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright（`ACDIAN_PLAYWRIGHT`、`PLAYWRIGHT_BROWSERS_PATH`）；Swift 测试编译需带上 `Sources/` 下全部非入口文件（`ls Sources/*.swift | grep -v AcdianApp.swift`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

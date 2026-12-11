# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 英文单词自动补全与拼写纠错（2026-12-11，`Sources/AppModel.swift`、`Resources/editor-extras.js`、`Resources/live-editor.js`）：输入 ≥ 3 字母英文单词时调用 `NSSpellChecker` + 当页词表自动弹出候选，按右方向键 `→`（或回车）补全，并开启编辑器原生拼写红线提示。
- 精简侧栏与统一 `⌘P` 入口（2026-12-11，`Sources/ContentView.swift`、`Sources/CommandPalette.swift`、`Sources/QuickJump.swift`、`Sources/AppModel.swift`、`AGENTS.md`）：移除侧栏搜索框与「组件」入口，`⌘P` 统一检索页面/正文/`#标签`/命令，弹窗按侧栏宽度在文章区居中。
- 批注外部热重载与 `@AI名称` 轻量 Markdown 渲染、侧栏目录树缩进修复、模块首页去副标题与书刊化改版均已落地；本机已配 `com.acdian.backup` 每日自动同步本地镜像。

## 下一步

- 在 ACdian Mac 端核验英文单词自动补全（`→` 采纳）、拼写红线与 `⌘P` 统一搜索；按需完成 Google Drive 异地备份接入或打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

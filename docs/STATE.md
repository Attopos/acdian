# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 工作台首页改版为多列极简分组目录（2026-12-11，`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`）：移除顶部 Tab 栏与卡片内标签/日期/摘要/外链，改为 2–3 列自适应分组区块 + 纯文章标题列表，一屏看清模块结构。
- 英文单词自动补全与拼写纠错（2026-12-11，`Sources/AppModel.swift`、`Resources/editor-extras.js`、`Resources/live-editor.js`）：输入 ≥ 3 字母英文单词时调用 `NSSpellChecker` + 当页词表弹出候选，按 `→` 补全，并开启原生拼写红线提示。
- 侧栏精简（去搜索框、去组件入口、缩进修复）、`⌘P` 统一搜索与居中、批注外部热重载与 `@AI名称` 轻量 Markdown 渲染均已落地；本机已配每日本地镜像 `launchd` 与每周日 21:00 Google Drive 备份自动化。

## 下一步

- 在 ACdian Mac 端核验工作台多列目录、英文单词补全（`→`）与 `⌘P` 统一搜索；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

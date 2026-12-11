# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 批注外部热重载与 AI 回复轻量渲染（2026-12-11，`Sources/AppModel.swift`、`Sources/NativeViews.swift`、`Resources/comments.js`、`Resources/live-editor.js`、`Resources/live-editor.css`）：复用 `watchOpenPage` 监测 `.comments.json` 外部变更并无感热重载；支持 `@AI名称` 胶囊标识与 AI 卡片区分，回复内支持轻量 Markdown（加粗/斜体/代码/代码块/列表/引用/链接）。
- 侧栏目录树层级缩进修复（2026-12-11，`Sources/ContentView.swift`）：收口 `TreeLayout`（每级 16pt 步进、子文件起点落在父目录文字右侧、加深引导线并提亮展开父目录）。
- 模块首页去副标题行、行内数学公式修复、侧栏搜索重构、阅读器与工作台书刊化改版均已落地。

## 下一步

- 在 ACdian Mac 端核验批注热重载与 `@AI名称` 轻量 Markdown 渲染、侧栏展开缩进、模块首页与 Teaching 公式表现；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

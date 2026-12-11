# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 内容区全局衬线书刊字体（2026-12-11，`Resources/live-editor.css`、`Resources/reader.css`、`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`、`Sources/ContentView.swift`、`Sources/ModuleViews.swift`）：正文、标题、工作台清单与批注统一采用 `New York` + `Source Han Serif SC` / `Songti SC` 衬线栈，侧栏与按钮保持无衬线。
- 工作台首页改版为单列合流清单（2026-12-11）：不拆板块、无卡片框，按最近更新倒序排列（左侧标题 + 右侧极淡领域词）。
- 英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简（去搜索框/组件入口/缩进修复）、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验 New York + 宋体全内容区衬线排版、单列工作台清单与单词自动补全；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

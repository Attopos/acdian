# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 跨端字体分层调优（2026-12-11，`Resources/live-editor.css`、`Resources/reader.css`、`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`、`Sources/ContentView.swift`、`Sources/ModuleViews.swift`）：大标题（页标题、H1–H3、模块名）用苹果原生 `New York` + `PingFang SC`，正文、工作台清单与批注用 `SF Pro` + `PingFang SC` 并将加粗柔和至 `600`，全端（Mac/iPhone/iPad）原生一致且中英字重统一。
- 工作台首页改版为单列合流清单（左侧标题 + 右侧极淡领域词）；英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验标题 New York + 正文苹方排版与单列工作台清单；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 顶栏右侧常驻模块切换条（2026-12-11，`Sources/ContentView.swift`）：在 `TabStrip` 右侧新增独立分段胶囊容器（`TopBarModuleBar`），一键切换并进入各模块首页，视觉上与左侧底部贴合的文档标签页明确区分。
- 全部模块首页统一为单列合流书刊清单（2026-12-11，`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`、`Sources/ModuleViews.swift`）：32pt New York 模块名 + 居中单列（左侧标题 + 右侧极淡领域词）。
- 排版与功能调优：大标题 New York + 正文 SF Pro/苹方（500 加粗）、连续图片间距收紧至 ~26px、英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验顶栏常驻模块切换条与各模块首页样式；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

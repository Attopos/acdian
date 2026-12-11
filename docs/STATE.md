# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 彻底移除侧栏，全面转向无侧栏纯纸面架构（2026-12-11，`Sources/ContentView.swift`、`Sources/SplitView.swift`、`Sources/AppModel.swift`、`Sources/AcdianApp.swift`、`Sources/CommandPalette.swift`、`Sources/QuickJump.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`）：移除左侧侧栏，将「设置」齿轮迁至顶栏最右侧模块条旁；模块单列首页支持右键分屏/Finder/移动/删除；弹窗全窗居中，沉浸全屏仅淡出顶栏与状态栏。
- AI Key 存本机 `0600` 私有文件（零钥匙串弹窗）；玫瑰粉和谐三色板与 `0.5px` 留白；正文最大宽度扩至 `900px`；`⌘L` 普通批注、`⌘E` DeepSeek 待输入问答框、`⇧⌘E` 行内代码。
- 思源宋体 + New York 统一排版、全模块单列书刊清单与「继续阅读」、去 `#tag` 胶囊、英文单词补全（`→`）与拼写红线、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验无侧栏纯纸面构图与顶栏右侧设置/模块条；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

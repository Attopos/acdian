# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 首页 Subtag 横向整合筛选（2026-12-11，`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`）：移除列表右侧重复展示的 Subtag 列，改为标题下方极轻横向 Subtag 筛选条（`全部` + 各子分类，仅存在多个分组时显示）；列表恢复纯标题行，仅在「全部」视图悬停时于右侧淡显所属 Subtag。
- 无侧栏纯纸面架构与「目录即标签」（`Sources/ContentView.swift`、`AGENTS.md`）：移除侧栏、模板推荐行与顶栏 `+` 按钮（新建走 `⌘N`），「设置」移至顶栏最右端且顶栏与红绿灯齐平（`38pt` `.unifiedCompact`）；模块首页支持右键管理。
- AI Key 存本机 `0600` 私有文件（零钥匙串弹窗）；玫瑰粉和谐三色板与 `0.5px` 留白；正文最大宽度 `900px`；`⌘L` 普通批注、`⌘E` DeepSeek 待输入问答框、`⇧⌘E` 行内代码。
- 思源宋体 + New York 统一排版、沉浸全屏淡入淡出、Apple Books 微动效、「继续阅读」、英文单词补全（`→`）与拼写红线、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验首页横向 Subtag 筛选条与纯标题悬停效果；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

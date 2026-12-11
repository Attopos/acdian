# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 无侧栏纯纸面架构与「目录即标签」平铺筛选（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`AGENTS.md`）：彻底移除左侧侧栏、模板推荐行与顶栏 `+` 按钮（新建走 `⌘N`），「设置」移至顶栏最右端；所有模块单列首页支持点击右侧 Subtag 词原地筛选（标题旁显示 `Subtag ×` 取消）及右键管理，并将「主目录 = Tag、最多一层子目录 = Subtag、无归类挂主目录」写入 `AGENTS.md`。
- AI Key 存本机 `0600` 私有文件（零钥匙串弹窗）；玫瑰粉和谐三色板与 `0.5px` 留白；正文最大宽度 `900px`；`⌘L` 普通批注、`⌘E` DeepSeek 待输入问答框、`⇧⌘E` 行内代码。
- 思源宋体 + New York 统一排版、沉浸全屏淡入淡出、Apple Books 微动效、「继续阅读」、英文单词补全（`→`）与拼写红线、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验无侧栏纯纸面构图与首页点击 Subtag 原地筛选；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

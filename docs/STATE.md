# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 侧栏目录树层级缩进修复（2026-12-11，`Sources/ContentView.swift`）：收口 `TreeLayout`（每级 16pt 步进、固定文件夹图标宽 13pt、子文件起点 42pt 落在父文件夹标题右侧、展开态父目录提亮并加深竖向引导线至 0.11）。
- 模块首页去副标题行（2026-12-11，`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`、`AGENTS.md`）：Mac 与 iOS 工作台页头仅保留 module 名称，移除名称下方的介绍行，并将此约束写入 `AGENTS.md`。
- 行内数学公式修复与侧栏搜索重构（2026-12-11，`Resources/live-editor.js`、`Resources/live-editor.css`、`Sources/ContentView.swift`）：`.cm-inline-math` 改为 `inline-block` 防列表叠字且仅双击展源码；侧栏搜索增加 `全部 / 文件名 / 正文提到` 过滤胶囊并降噪。
- 阅读器与工作台书刊化改版、待办项勾选自动折叠、iPhone 主框架、对照抽屉与知识网络均已落地。

## 下一步

- 在 ACdian Mac 端核验侧栏展开缩进、模块首页无副标题、侧栏搜索与 Teaching 公式表现；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

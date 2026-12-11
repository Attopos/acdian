# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 首页画册目录排版与全局统一衬线字体（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`）：新增 `Font.editorial`（New York + Noto Serif SC 级联），首页标题、左缘 `INDEX` 索引、继续阅读与文章列表全量统一衬线；文章列表按子分类自动分节并带单条细线分隔，短标题集（如 Design）自动双列排布、长标题保持单列，去掉逐行横线与灰底框，悬停以玫瑰粉圆点与 2.5pt 轻位移反馈。
- 全局暖纸质感背景 & 顶栏无色块融合 & 移除 Design 画布首页 & 左上角 Logo（`Sources/ContentView.swift`、`Sources/SplitView.swift`、`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`iOS/ReaderApp.swift`）：`#F8F5EE` 暖纸底色 + 低噪点纸纹平铺，顶栏与纸面无缝融合仅留 `1pt` 细线。
- 无侧栏纯纸面架构（`38pt` 顶栏、`⌘N` 新建）、AI Key 本机 `0600` 文件存储、玫瑰粉和谐三色板与 `0.5px` 留白、`900px` 正文宽度、`⌘L`/`⌘E` 批注与 DeepSeek 问答均已落地。

## 下一步

- 在 ACdian Mac 端核验 `Design`、`Atlas`、`wandering-wondering` 首页分节双列/单列排布与全局衬线字体；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

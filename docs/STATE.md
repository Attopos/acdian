# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 全局丝滑动效系统 `ACMotion`（2026-12-11，`Sources/ContentView.swift`、`Sources/QuickJump.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Sources/AppModel.swift`、`Resources/live-editor.css`）：统一使用 `timingCurve(0.22, 1, 0.36, 1)`（0.32s–0.38s）与柔和弹簧曲线，补全开/关页面交叉淡化、模块与 Subtag 切换淡变、搜索/命令面板双向进出动画、沉浸模式缓入缓出与正文入场动效。
- 首页画册目录排版与全局衬线字体：`Font.editorial`（New York + Noto Serif SC）统一首页标题、左缘 `INDEX` 索引、继续阅读与分节双列/单列文章列表；`#F8F5EE` 暖纸底色 + 低噪点纸纹平铺，顶栏 `52pt` `.unified` 无色块融合与 `26pt` 左上角 Logo。
- 无侧栏纯纸面架构（`⌘N` 新建）、AI Key 本机 `0600` 文件存储、玫瑰粉和谐三色板与 `0.5px` 留白、`900px` 正文宽度、`⌘L`/`⌘E` 批注与 DeepSeek 问答均已落地。

## 下一步

- 在 ACdian Mac 端核验开/关页面、切换模块、搜索面板与沉浸模式过渡帧率与节奏；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

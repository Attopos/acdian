# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 顶栏无遮挡点击修复与红绿灯直排居中（2026-12-11，`Sources/AcdianApp.swift`、`Sources/ContentView.swift`、`Sources/AppModel.swift`）：彻底移除会吞掉点击的空 `NSToolbar`，改在 `AppDelegate` 直接定位红绿灯与 `44pt` 顶栏垂直居中（含缩放/全屏同步），设置按钮改为窗口级 `SettingsOverlay` 浮层。
- 全局丝滑动效系统 `ACMotion`（`Sources/ContentView.swift`、`Sources/QuickJump.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Sources/AppModel.swift`、`Resources/live-editor.css`）：统一 `0.32s–0.38s` 柔和缓出与弹簧曲线，覆盖开/关页、模块与 Subtag 切换、搜索面板双向进出及沉浸模式。
- 首页画册目录排版与全局暖纸衬线：`Font.editorial`（New York + Noto Serif SC）、左缘 `INDEX` 上标两级索引、自适应双列/单列文章分节、`#F8F5EE` 暖纸肌理、顶栏无色块融合与 `24pt` 左上角 Logo。

## 下一步

- 在 ACdian Mac 端核验顶栏所有按钮（Logo、标签页、模块切换、设置浮层）点击响应与红绿灯对齐；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 左侧边缘悬停弹出模块轮盘 `ModuleWheelOverlay`（2026-12-11，`Sources/ModuleViews.swift`、`Sources/ContentView.swift`）：移除右上角模块切换条，顶栏仅保留左上角 Logo + 标签页与右上角设置按钮；鼠标移至窗口左缘自动弹簧展开半圆暖纸轮盘（圆形图标徽章 + 衬线模块名，点击即切并自动收起，移出 220ms 柔和回弹，沉浸模式自动隐藏）。
- 富文本格式切换与 Markdown 隐藏修复（`Resources/format-toolbar.js`、`Resources/live-editor.js`、`Resources/cjk-emphasis.js`、`Resources/live-editor.css`）：修复嵌套加粗/斜体重复点击误叠 `****` 的问题，3 个及以上连续下划线（`_____`）原样保留。
- 顶栏无遮挡点击（`50pt` 无 `NSToolbar`、红绿灯直排、设置走 `SettingsOverlay`）、全局 `ACMotion` 动效、画册目录排版（`Font.editorial` + 左缘 `INDEX` + 自适应双列/单列分节）与 `#F8F5EE` 暖纸肌理均已落地。

## 下一步

- 在 ACdian Mac 端体验左缘悬停模块轮盘的弧度、半径与触发灵敏度；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

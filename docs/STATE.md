# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 富文本格式切换与 Markdown 隐藏修复（2026-12-11，`Resources/format-toolbar.js`、`Resources/live-editor.js`、`Resources/cjk-emphasis.js`、`Resources/live-editor.css`）：修复嵌套格式下重复点击斜体/加粗时将其他格式标记误包成 `****` 叠加的问题（点两次准确取消）；3 个及以上连续下划线（`_____` 填空线）不再误解析为斜体/加粗而吃掉下划线；隐藏标记追加 `color:transparent`。
- 顶栏无遮挡点击修复与 `50pt` 舒展尺寸（`Sources/AcdianApp.swift`、`Sources/ContentView.swift`、`Sources/AppModel.swift`）：移除空 `NSToolbar`，直排红绿灯居中，设置按钮走窗口级 `SettingsOverlay` 浮层。
- 全局丝滑动效 `ACMotion`、首页画册目录排版（`Font.editorial` 统一衬线 + 左缘 `INDEX` 上标两级索引 + 自适应双列/单列分节）与 `#F8F5EE` 暖纸肌理均已落地。

## 下一步

- 在 ACdian Mac 端核验加粗/斜体嵌套切换、填空下划线渲染与顶栏点击手感；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

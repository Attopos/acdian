# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版）。
- 性能与纸纹优化（2026-12-11，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`、`Resources/light.css`、`Resources/reader.css`）：恢复并强化暖棉纸纹理可见度（单层无重叠合成）；缓存 `ModuleHomeView` Subtag 分组，剥离列表行 `@EnvironmentObject` 订阅避免无关重绘。
- iOS 1.8.0 同步适配（`project.yml`、`Sources/AIService.swift`、`iOS/ReaderScreens.swift`、`iOS/EditorHost.swift`、`iOS/WorkspaceScreen.swift`）：接入 `AIService.swift`、同步每模块主题强调色注入编辑器、暖纸衬线列表与极简页签图标，版本号统一升至 `1.8.0`。
- 1.8.0 全套 Mind Palace 体验：无侧栏纯纸面、`50pt` 无 `NSToolbar` 融合顶栏、左缘悬停通透模块轮盘、首页左缘 `INDEX` 上标两级目录与自适应双列分节、模块主题色贯通选中/高亮、`⌘,` 玫瑰粉双栏设置弹窗、三语全覆盖、`ACMotion` 动效与富文本嵌套格式修复均已落地。

## 下一步

- 核验 1.8.0 Mac 安装包与 iOS TestFlight 上传包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

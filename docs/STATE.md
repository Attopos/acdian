# 状态

更新：2026-12-19

## 现在

Mac 和 iOS / iPadOS 版 **1.9.2**（TestFlight 最新已上传 **1.9.2 Build 6**）。
- **iPhone 无侧栏导航对齐 Mac**：`sizeClass == .compact` 改用单层 `NavigationStack`（`IOSCompactWorkspace`），彻底移除旧侧栏文件树和「主页」入口；顶层直接展示 `IOSLauncherView` 与全局搜索，点击任意模块直达模块首页（`IOSModuleHomeView` / `EditableWorkspace` / `IOSBookLibraryScreen`），原生左滑返回逐层回退。
- **Books 电子书首屏防白屏与加载加速**：`EPUBSchemeHandler` 将 HTML 注入移至后台线程、仅加载当前字体的 `@font-face` 并预热字体缓存；统一 HTML v3 预包布局壳层、非封面图片 `loading="lazy" decoding="async"`、CSS 改用 `text-rendering: auto` 并合并 safe-area/resize/图片加载引起的重复全书重排；`IOSEPUBReaderScreen` 在 WebView 首帧就绪前保留同色纸面加载态并平滑淡入，消除打开白屏与 4–5 秒卡顿。
- **全端体验优化**：图片细节展示防遮挡、正文渲染层中英文/数字视觉间距、全端防卡死与 `Book Library` 一等模块。

## 下一步

- 按需上传新版 iOS TestFlight 构建并在真机验证 iPhone 导航与 Books 翻页加载表现。
- 按需对 `Arena` 首页做精简 3 组结构以及后续统一整理各模块文章分类。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

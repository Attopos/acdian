# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 首页左缘留白两级 Tag 索引（2026-12-11，`Sources/ModuleViews.swift`、`Sources/WorkspaceView.swift`）：移除易截断的横向筛选条，改为仅在模块首页出现的左缘无边框竖排 `SubtagRail`（支持一级大类筛选与二级原地展开细筛、显示条目数，无子分类模块自动隐藏，进文章保持 100% 无侧栏纯纸面）。
- 全局暖纸质感背景 & 移除 Design 画布首页 & 左上角 Logo（`Sources/ContentView.swift`、`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`iOS/ReaderApp.swift`）：解除 Design 路线图画布绑定，统一 `#F8F5EE` 暖纸底色与低噪点纸纹平铺，顶栏左上角放回 `BrandMark`。
- 无侧栏纯纸面架构（`38pt` `.unifiedCompact` 顶栏、`⌘N` 新建）、AI Key 本机 `0600` 文件存储、玫瑰粉和谐三色板与 `0.5px` 留白、`900px` 正文宽度、`⌘L`/`⌘E` 批注与 DeepSeek 问答均已落地。

## 下一步

- 在 ACdian Mac 端核验 `Design`、`Atlas`、`wandering-wondering` 首页左缘两级 Tag 筛选体验；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

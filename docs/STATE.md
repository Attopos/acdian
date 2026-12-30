# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **全站视觉统一（含 Library 书架与 EPUB/PDF 阅读器、左右抽屉与浮层）**：书架去掉拟物 3D 木隔板、书页厚边、做旧噪点与挂带，统一为平面双极性剪纸卡片网格；EPUB 默认同步至 `.auto`（`#FAF8F4` / `#161415`，暖纸微调为 `#F3EFE8`），保留统一顶栏 `TabStrip` 与红绿灯，左抽屉改为带全局柔光遮罩与右目录完全对称的选态。
- **去除全端常驻显式搜索框，贯通 `⌘F` 本页与 `⇧⌘F` 全局**：移除启动页、模块首页、工作台、卡片索引、EPUB 目录与 iPad 侧栏全部常驻搜索输入框；统一由 `⇧⌘F` 唤起全库检索、`⌘F`（触屏下拉或顶栏放大镜）按需唤起右上角浮动 `ACFloatingFindBar`（覆盖启动页、模块页、工作台、卡片索引、路线图、书库、附件、垃圾桶、Markdown、EPUB 与主/分栏 PDF）。
- **每个图形素材严格对应真实功能与语义**：移除题头无功能装饰 `ACMastheadMotif`、随机哈希卡片图与无关联 Toast 贴片；20 枚 `ACCutoutMotif` 一一对应 13 个功能模块（启动页与侧栏 `22×22` 徽章同源）、12 类文档角色（`书摘`/`剪藏`/`交互`/`对标`/`技术`/`拆解`/`随笔` 等同时驱动精选卡插画与眉标）及对应空态。

## 下一步

- 实际体验 Mac 版书库、EPUB 翻页抽屉、无搜索框首页及 `⌘F` / `⇧⌘F` 手感；确认后发 TestFlight 在 iPhone / iPad 验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

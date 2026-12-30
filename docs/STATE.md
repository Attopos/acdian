# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **全站视觉统一与 Logo 主导极窄左侧栏**：Mac 左抽屉收窄为 `108pt` 竖向图标轨，以 `46×46`（`1.36x` 紧凑构图）双极性剪纸 Logo 为绝对视觉中心（选中 `玫红白` / 未选 `白玫红`），下方 `9.5pt` 低对比度（`34%–56%`）文字仅做弱化辅助说明且完整不截断；iPad 模块侧栏同步为 `56×56` 双列 Logo 网格。书架与 EPUB 阅读器底色（`#FAF8F4` / `#161415`）、顶栏与遮罩全量对齐。
- **去除全端常驻显式搜索框，贯通 `⌘F` 本页与 `⇧⌘F` 全局**：全端移除常驻搜索输入框，统一由 `⇧⌘F` 唤起全库检索、`⌘F` 按需唤起右上角浮动 `ACFloatingFindBar`（覆盖启动页、模块页、工作台、卡片索引、路线图、书库、附件、垃圾桶、Markdown、EPUB 与主/分栏 PDF）。
- **每个图形素材严格对应真实功能与语义**：20 枚 `ACCutoutMotif` 一一绑定 13 个功能模块与 12 类文档角色（`书摘`/`剪藏`/`交互`/`对标`/`技术`/`拆解`/`随笔` 等同时驱动精选卡图案与眉标）及对应空态。

## 下一步

- 实际体验 Mac 版 `108pt` Logo 左侧轨、书库/EPUB 及 `⌘F` / `⇧⌘F` 手感；确认后发 TestFlight 在 iPhone / iPad 验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

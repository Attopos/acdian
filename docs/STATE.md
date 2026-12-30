# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **双层左侧栏分级导航（Bear 2 × Linear 模式）**：全端废除页面顶部分类胶囊标签栏；Mac 左抽屉升级为「左轨 `108pt` Logo 图标栏 + 右列 `232pt` 可展开分级目录树」（覆盖工作台分组、多层子目录与页面、书库书籍、附件分栏），iPad/iOS 侧栏同步支持工作台分组与文件夹直跳及页内展开。
- **模块题头单一无框徽记 + 原序编辑部列表（废除三卡重复背景）**：移除把图案重复贴在 3 张精选卡底板的设计；每个模块的剪纸炭笔图案仅作为该模块唯一身份印记无框印于题头右侧（`ACEditorialMasthead`），正文保持纯粹单栏结构化分组——工作台按原序完整呈现 `role` / `status` 胶囊 / `summary` / 子链接，目录页按分组呈现标题、作者与单行 `TL;DR` 摘要（零冗余计数与重复组名）。
- **无常驻显式搜索框（`⌘F` 本页 / `⇧⌘F` 全局）与全站纸色统一**：所有页面不设常驻搜索框，按需由 `⌘F` 唤起右上角浮动 `ACFloatingFindBar`；书库平面卡片与 EPUB `.auto`（`#FAF8F4` / `#161415`）全量拉齐。

## 下一步

- 实际体验 Mac 版双层左侧栏分级跳转、`Arena` 完整档案行及题头无框印记手感；确认后发 TestFlight 在 iPhone / iPad 验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

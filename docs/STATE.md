# 状态

更新：2026-12-15

## 现在

Mac 和 iOS / iPadOS 版 **1.9.1**（TestFlight 最新已上传 **1.9.1 Build 4**）。
- **Library 独立模块 & Workspace 自动发现**：`Book Library` 升级为 `PageModule.Kind.books` 一等模块（移除悬浮态 `showingBookLibrary`）；`WorkspaceDocument` 自动发现未登记 `.md` 并保持对象子目录不平铺。
- **批注与编辑器打磨**：批注采用极简无边框流 + 贴纸头像（无名字、无 timestamp、左头像右正文两栏对齐、右上角 `Comments` 标题点击循环跳转）；Attachments 支持重命名、按添加时间排序与一键清理未引用附件；iPad 侧栏收窄（`210–268pt`）；交互动画块（`acdian-interactive`）禁止切源码且修复长文档加载截断，只允许整块删除。
- **三端统一书刊视觉与端侧差异**：统一暖羊皮纸色板、`PaperSurface`、`Font.editorial` 与 YAML `author` 署名；iOS Books 阅读器已系统重构（沉浸态根级隐藏状态栏、Apple Books 极简 HUD + 右下角悬浮菜单、单层 Reading Settings 含实时 `WKWebView` 预览与二级字体/行距面板、120Hz `CADisplayLink` 翻页、对称上下左右边距、跟随系统暗色、无重复标题）；保留 Mac 双页与 iPad `Teaching/` PencilKit 手写层。

## 下一步

- 按需对 `Arena` 首页做精简 3 组结构（行尾轻量显示 `岗位 · 日期`）以及后续统一整理各模块文章分类。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

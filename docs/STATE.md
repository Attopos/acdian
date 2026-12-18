# 状态

更新：2026-12-18

## 现在

Mac 和 iOS / iPadOS 版 **1.9.2**（TestFlight 最新已上传 **1.9.2 Build 6**）。
- **图片细节展示图层修复**：`rich-text.js` 发送 `imageViewer` 消息补全 `currentPath`（避免被主编辑器路径校验丢弃），打开图片细节展示页时隐藏 Mac 端 `FloatingOutline`、`ModuleWheelOverlay` 与右上角参考浮标，不再覆盖在图片之上。
- **渲染层中英文/数字视觉间距**：在 `rich-text.js`、`live-editor.js`、`live-editor.css` 中为正文与渲染块的中日韩字符与数字/字母边界自动添加 `0.18em` 视觉间距，不改写原文也不影响光标与复制。
- **全端防卡死与系统性性能优化**：`acdian-interactive` 与 Mermaid 改为视口懒加载、离屏暂停与 LRU 回收；移除全局 `subtree` `MutationObserver`、修复长文档全选卡顿/0 批注每帧测量/O(N²) 排版与菜单监听泄漏；Swift 侧 PDF 异步解析、EPUB 字体与编辑器资源异步缓存、批注异步落盘与可取消后台索引。
- **Library 独立模块 & Workspace 自动发现**：`Book Library` 升级为 `PageModule.Kind.books` 一等模块；`WorkspaceDocument` 自动发现未登记 `.md` 并保持对象子目录不平铺。
- **全端原生组件化升级 & 书刊视觉**：Mac 原生 `Settings`、iOS 原生查找/键盘/缩略图/QuickLook/侧栏、统一暖羊皮纸色板与 iOS Books 120Hz 翻页体验。

## 下一步

- 按需对 `Arena` 首页做精简 3 组结构（行尾轻量显示 `岗位 · 日期`）以及后续统一整理各模块文章分类。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

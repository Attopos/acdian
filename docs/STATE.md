# 状态

更新：2026-12-16

## 现在

Mac 和 iOS / iPadOS 版 **1.9.2**（TestFlight 最新已上传 **1.9.2 Build 6**）。
- **全端防卡死与系统性性能优化**：`acdian-interactive` 与 Mermaid 改为视口懒加载、离屏暂停与 LRU 回收；移除全局 `subtree` `MutationObserver`、主题观察器防点击误触发、修复长文档全选工具栏卡顿/0 批注每帧测量/O(N²) 排版与菜单监听泄漏；Swift 侧 PDF 异步解析、EPUB 字体与编辑器资源 `NSCache` 异步缓存、iPad 消除 600ms 轮询风暴、批注异步落盘、`backlinks` 预过滤与可取消后台索引。
- **Library 独立模块 & Workspace 自动发现**：`Book Library` 升级为 `PageModule.Kind.books` 一等模块（Apple Books Recent 排序、iPhone 固定 2 列 `LazyVGrid`、封面身份防串图）；`WorkspaceDocument` 自动发现未登记 `.md` 并保持对象子目录不平铺。
- **全端原生组件化升级**：Mac 偏好设置迁移为原生 `Settings { ... }` 独立窗口（标准 `⌘,`）；iOS 编辑器与 PDF 启用原生 `UIFindInteraction` 查找、原生键盘 `ToolbarItemGroup(.keyboard)`、附件网格采用 `QLThumbnailGenerator` 硬件缩略图、图片/通用附件接入 `QuickLook` 预览、侧栏采用 `.searchScopes` + `.swipeActions` + `ContentUnavailableView`；批注与 Attachments 保持既有极简工作流。
- **三端统一书刊视觉与端侧差异**：统一暖羊皮纸色板、`PaperSurface`、`Font.editorial` 与 YAML `author` 署名；iOS Books 1.9.2 采用原生 `WKWebView.buildMenu` 选中高亮 + `.confirmationDialog`、原生 `Menu`/`Stepper`、启动直达上次书籍、单次排版秒开、120Hz `CADisplayLink` 速度继承翻页与后台纹理预缓存、根级沉浸状态栏隐藏与对称边距；保留 Mac 双页与 iPad `Teaching/` PencilKit 手写层。

## 下一步

- 按需对 `Arena` 首页做精简 3 组结构（行尾轻量显示 `岗位 · 日期`）以及后续统一整理各模块文章分类。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

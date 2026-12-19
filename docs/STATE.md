# 状态

更新：2026-12-19

## 现在

Mac 和 iOS / iPadOS 版 **1.9.4**（TestFlight 最新已上传 **1.9.4 Build 2**）。
- **EPUB 高亮、字体防闪、单击翻页与 `Reader/` 书摘**：修复触摸合成 `mouseup` 导致的单击连翻两页与动画中断；`buildUniformRects` 排序合并与行间钳位并去多余边框；`@font-face` 改 `font-display: block` + `ac-font-loading` 首帧淡入消除打开字体闪烁；自动书摘直写 `Reader/<书名>.md`（Readwise Reader 风格）。
- **EPUB 阅读器与微内核架构优化**：改用 `b1:` 内容指纹主键 + 语义锚点（按 `bookID` 独立防抖、`max(local, iCloud)` 合并及旧路径迁移）；`EPUBArchiveIndex` 按需解压 + 三章滑动窗口（`__acdian_reader__.html`）+ 图表抗跳变/尾页校验；双端会话化快速连翻与 Metal 0.03s 预热/未命中瞬切降级；落地 `DocumentKernel` 插件微内核与 `TieredSearchEngine`（热 LRU + 系统 SQLite FTS5 trigram 书内/全库搜索）。
- **全端零砍功能架构瘦身与性能优化**：拆出 `EditorChromeState` 隔离高频状态、外置 `Resources/epub/` 资产、统一 `WorkspaceDocument` 索引与 iOS memo 缓存、`rich-table.js` 零分配快路径。
- **随机旧笔记盲盒 & Flash Card**：新增跨端 [BlindBox.swift](Sources/BlindBox.swift)（iPhone 首页左上角 / Mac 顶栏右上角小盲盒入口，按日随机抽 90 天前旧笔记展示标题与前 5 行摘录）；语音录入更名为 `Flash Card`，`AIKeychain` 改由私有 iCloud 容器 `Config/ai-key` 跨端同步 Key 并补齐 iOS「测试连接」。
- **iOS 语音闪念与 DeepSeek 后台整理**：底部大号「按住 说话」按钮实时转写落盘并后台调 DeepSeek V4.1 Flash 整理成文与反馈。
- **图片展示层修复 & 中英文视觉间距**：图片细节页隐藏悬浮目录/模块浮标；正文与渲染块自动添加 `0.18em` 中英数间距。

## 下一步

- 运行并验收双端构建与全部 EPUB/内核/搜索/持久化和真实 WebKit 压测套件；真机连线实测 iOS 快速翻页、书内搜索与语音闪念。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

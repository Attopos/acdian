# 状态

更新：2026-12-25

## 现在

Mac 和 iOS / iPadOS 版 **1.9.10**（TestFlight 已上传 **1.9.10 Build 1**；全仓五大板块系统性 bug / 性能 / edge-case 排查、三波修复与对抗复审已合入）。
- **核心存储、同步与搜索加固**：修复读取笔记静默删 H1 自动落盘、无改动标题卡死退出、磁盘检查掐断自动保存、批量删除与后台垃圾桶清理（保留 `.drawing` 手写画稿）、`%`/`#`/`.` 特殊文件名、只读模块大小写绕过、`vault_fts` 主线程锁死与 `TieredSearchEngine` `dbLock` 解压阻塞、短中文 B-tree 检索与历史栈污染。
- **EPUB / PDF 与编辑体验加固**：补齐 EPUB HTML 清理与外链协议白名单、修复滚动模式跨章加载与短章分栏死锁、iOS PDF URL 惰性加载防 OOM、iCloud 高亮冲突合并与进度防覆写、Zip64/流式解压、封面降采样、Mac 夜间卷页与 PDF 进度；修复实时编辑器同文档 `revision` 丢编辑、iOS 拼音回车删英文、重命名孤儿批注、表格与长文档 O(N) 卡顿、Mac 代码复制与分屏快照接线。
- **组件、AI 语音、分享扩展与双端壳**：修复 JD 抽屉保存失效、路线图 NaN 崩溃与栅格死锁、语音首次授权/蓝牙路由/失败删音频、分享扩展大图 OOM/嵌套协调器/真超时、手写画板云端覆盖、iPad 120FPS 滚动重绘风暴、iOS 清理附件保护贴纸、多语言补齐与首启语言。

- **ACdian Design System v1（95/5 单色 + 玫红穿心 + 黄金混血对齐）**：新建双端真源 `DesignTokens.swift`，校准净骨米纸 `#F4F2EE` / 哑光炭黑 `#111112` 与高对比玫红 `#D62872`/`#F24C94`；模块全量归零为纯单色并消除彩虹壳；重构 44pt 单基线顶栏、手绘 1.75px 单线图标与偏置色块、手绘空态与居中 760pt 正文轴；左模块与右目录统一为对称 264pt 基准线边缘抽屉。

## 下一步

- 真机体验全量加固版本；按需升版本号（重置 `CURRENT_PROJECT_VERSION` 为 `"1"`）发 1.9.10 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

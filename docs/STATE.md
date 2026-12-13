# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 新增 **书库（Book Library）与原生 `.epub` 阅读器**（2026-12-13，`Sources/BookLibrary.swift`、`Sources/EPUBReader.swift`）：
  - 书籍存于 `Attachments/books/`（随 iCloud 同步，支持拖拽/导入 `.epub` 与 `.pdf` 并自动重名防覆盖）；顶栏与 `⌘P` 可一键呼出书架浮层，展示封面、书脊质感、阅读进度条，已预置《走出帝制 - 秦晖.epub》。
  - 内置 EPUB 解析与 `acdian-epub://` 离线阅读器（主视图与分屏均可用）：支持暖纸/暗色主题切换、宋体衬线排版、分层目录侧栏、章节切换（按钮与 `←`/`→`）、字号调节、内部链接跳转与阅读进度自动记忆。
- 完成全工程系统性逻辑与性能优化（`bbf3cc2`、`9d5c400`）：修复目录迁移覆盖 `.acdian`、路线图保存死锁、贴纸缩放漂移，优化搜索/反向链接热路径与 Live Editor 局部解析/DOM 复用。

## 下一步

- 在 ACdian Mac 端打开右上角书库图标试读《走出帝制》，根据阅读体验继续打磨排版细节（如翻页模式、书签或划线批注）。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 新增 **书库（Book Library）与 Apple Books 级 `.epub` 阅读器**（2026-12-13，`Sources/BookLibrary.swift`、`Sources/EPUBReader.swift`）：
  - 书籍存于 `Attachments/books/`（随 iCloud 同步，支持拖拽/导入 `.epub` 与 `.pdf` 并自动重名）；顶栏右上角并排提供书库、贴纸库、设置入口，`⌘P` 亦可直达，已预置《走出帝制 - 秦晖.epub》。
  - EPUB 阅读器支持三种渲染模式（单页分页、双页对开书页含中缝阴影、连续滚动）、三种翻页动画（仿真翻页、滑动、无动画）、触控板滑动/左右边缘点击/键盘翻页与跨章无缝衔接；右上角 `Aa` 面板实时调节 5 种中文字体、字号、行距/字距/段距、页边距、4 套纸张主题、首行缩进与两端对齐，并附带可搜索分层目录、章节进度滑块与进度记忆。
- 完成全工程系统性逻辑与性能优化（`bbf3cc2`、`9d5c400`）：修复目录迁移覆盖 `.acdian`、路线图保存死锁、贴纸缩放漂移，优化搜索/反向链接热路径与 Live Editor 局部解析/DOM 复用。

## 下一步

- 在 ACdian Mac 端打开《走出帝制》体验双页对开、仿真翻页与 `Aa` 排版调节，按需继续迭代划线/书签/摘录到笔记。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 新增 **独立木质书架页（Book Library）与 Apple Books 级 `.epub` 阅读器**（2026-12-13，`Sources/BookLibrary.swift`、`Sources/EPUBReader.swift`、`Sources/EPUBPageCurlView.swift`、`Sources/EPUBHighlights.swift`）：
  - 书籍存于 `Attachments/books/`（随 iCloud 同步，支持拖拽/导入 `.epub` 与 `.pdf` 并自动重名），独立全页木质书架展示封面与进度，全部界面语言跟随设置联动，已预置《走出帝制 - 秦晖.epub》。
  - EPUB 阅读器对标 Apple Books：整书统一流（`__acdian_book__.html`）连续页码、默认暖羊皮纸与石板蓝标题/平头段落、顶部居中书名与左右双栏底部页码、顶部悬停自动显隐工具栏；基于 **Metal GPU 圆柱纸张卷曲着色器**实现 120Hz 纸质书卷页、背页透墨、曲率高光与双重投射阴影（支持点击/键盘/触控板及鼠标边缘拖拽跟手揭页）。
  - 选中文本支持 4 色紧贴对称高亮、批注、复制原文深链，并自动同步生成 `Attachments/books/<书名> · 书摘.md`（点击 `[[...epub#hl=...]]` 深链直达原书对应高亮并闪烁定位）。
- 完成全工程系统性逻辑与性能优化（`bbf3cc2`、`9d5c400`）：修复目录迁移覆盖 `.acdian`、路线图保存死锁、贴纸缩放漂移，优化搜索/反向链接热路径与 Live Editor 局部解析/DOM 复用。

## 下一步

- 在 ACdian Mac 端打开《走出帝制》体验 Metal 纸质卷页、4 色对称高亮与 `.md` 书摘深链跳转。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

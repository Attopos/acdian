# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.9.0**（Apple Books 级书库与 EPUB 阅读器全端落地，iOS 1.9.0 Build 1 正在发布 TestFlight）。
- **独立木质书架页与 Apple Books 级 `.epub` 阅读器（Mac + iPhone + iPad）**：
  - 书籍存于 `Attachments/books/`（随 iCloud 同步，支持拖拽/导入 `.epub` 与 `.pdf` 并自动重名）；纯 Swift `Compression` 框架 ZIP 解析（`Sources/EPUBZipArchive.swift`）零外部依赖直通 iOS/iPadOS 与 Mac，已预置《走出帝制 - 秦晖.epub》。
  - 整书统一流连续页码、默认暖羊皮纸与石板蓝标题/平头段落、顶部居中书名与底部页码；基于 **Metal GPU 圆柱纸张卷曲着色器**实现 120Hz 纸质书卷页、背页透墨、曲率高光与双重投射阴影。
  - 移动端深度适配（`iOS/IOSEPUBReader.swift`、`iOS/IOSBookLibraryScreen.swift`）：iPhone 自适应单页安全区排版、iPad 自适应双页对开、原生 `UIPanGestureRecognizer` 跟手斜角揭页与拇指快滑惯性翻页、点中区显隐沉浸顶/底进度栏与原生 `.sheet` 目录/`Aa` 面板。
  - 紧贴对称 4 色高亮（替换 WebKit 高行距原生选区），自动同步生成 `Attachments/books/<书名> · 书摘.md` 与 `[[...epub#hl=...]]` 原文深链跳转；点击已有高亮仅保留极简 `Delete`。

## 下一步

- 在 iPhone / iPad TestFlight 安装 1.9.0 实测《走出帝制》的触控卷页、高亮与 `.md` 书摘深链同步体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

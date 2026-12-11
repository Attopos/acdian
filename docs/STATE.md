# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 文章标题与正文统一衬线字体（2026-12-11，`Resources/live-editor.css`、`Resources/reader.css`）：正文、标题与批注统一使用 `"New York", "Source Han Serif SC", "Noto Serif SC", "Songti SC", ui-serif, Georgia, serif`，配合 500 柔和加粗与 ~26px 紧凑图片间距。
- 顶栏右侧常驻模块切换条（2026-12-11，`Sources/ContentView.swift`）：独立分段胶囊条一键切模块，与左侧贴底文档标签页明确区分。
- 全部模块首页统一单列书刊清单、英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验全篇统一衬线排版、顶栏常驻模块条与各模块首页；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

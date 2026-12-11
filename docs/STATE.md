# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 思源宋体排版与顶栏模块条调优（2026-12-11，`Resources/live-editor.css`、`Resources/reader.css`、`Sources/ContentView.swift`）：本机已装 `Noto Serif SC`，全篇统一 `"New York", "Noto Serif SC", "Source Han Serif SC", "PingFang SC"` + 600 加粗；高亮 `==highlight==` 增加 `2px` 内边距与 `3px` 圆角；`TopBarModuleBar` 改用 `ViewThatFits` 紧贴胶囊内容。
- 全部模块首页统一单列书刊清单、图片间距收紧至 ~26px、英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验高亮留白、思源宋体 + New York 排版与顶栏模块条；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 去掉正文 `#tag` 胶囊渲染与 `⌘P` `#标签` 入口（2026-12-11，`Resources/live-editor.js`、`Sources/CommandPalette.swift`、`Sources/Localization.swift`）：`#tag` 回归纯文本不打断纸面，检索统一依赖模块、目录与 `⌘P` 全文搜索。
- 沉浸阅读全屏模式丝滑过渡（2026-12-11）：双击留白先 180ms 淡出顶栏/侧栏/状态栏再进系统全屏，退出后 240ms 柔和浮现；切页/弹窗/批注带 150–180ms 微过渡；模块首页带极轻一行「继续阅读」。
- 思源宋体 + New York 统一排版（600 加粗、1px 高亮、~26px 图片间距）、顶栏紧贴式模块条、全模块单列书刊清单、英文单词补全（`→`）与拼写红线、批注热重载与 `@AI名称` 轻量渲染、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验去 `#tag` 胶囊与沉浸全屏手感；按需接入轻量 AI（批注一键 AI 回复 / 模块总结）或同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

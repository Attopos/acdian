# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 沉浸阅读模式、Apple Books 级微动效与轻量继续阅读（2026-12-11，`Sources/AppModel.swift`、`Sources/ContentView.swift`、`Sources/NativeViews.swift`、`Sources/QuickJump.swift`、`Sources/WorkspaceView.swift`、`Sources/ModuleViews.swift`、`Resources/live-editor.js`、`Resources/live-editor.css`）：双击正文两侧留白（或 `⇧⌘\` / `⌘P`）平滑隐去顶栏、侧栏与状态栏；切页、弹窗与批注加入 150–180ms 克制纸页微过渡；各模块首页标题下方新增极轻一行「继续阅读」。
- 思源宋体 + New York 统一排版（600 加粗、1px 高亮留白、~26px 图片间距）、顶栏紧贴式模块切换条、全模块单列书刊清单、英文单词补全（`→` 采纳）与拼写红线、`⌘P` 统一搜索、批注热重载与 `@AI名称` 轻量渲染、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验双击留白沉浸模式、切页/弹窗微动效与「继续阅读」轻量入口；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

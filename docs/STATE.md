# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 内置轻量 AI、折叠式设置面板与 `⌘L` 直达问答（2026-12-11，`Sources/AIService.swift`、`Sources/AppModel.swift`、`Sources/AcdianApp.swift`、`Sources/NativeViews.swift`、`Sources/ContentView.swift`、`Sources/CommandPalette.swift`、`Resources/comments.js`、`Resources/live-editor.css`、`build.sh`）：Keychain 加密存 DeepSeek Key（实测 `deepseek-flash` 连通）；设置改为手风琴折叠行并内置「测试」按钮；划选文字按 `⌘L` 立刻在卡片显示「AI 思考中…」并直接请求 `@deepseek` 解答，也可在批注里追问再按 `⌘L`；`⌘P` 支持总结当前页/模块。
- 去掉正文 `#tag` 胶囊与 `⌘P` `#标签` 入口；沉浸阅读全屏模式（双击留白 180ms 淡出进全屏、退出 240ms 柔和浮现）、Apple Books 微动效与模块首页极轻「继续阅读」均已落地。
- 思源宋体 + New York 统一排版（600 加粗、1px 高亮、~26px 图片间距）、顶栏紧贴式模块条、全模块单列书刊清单、英文单词补全（`→`）与拼写红线、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验划选按 `⌘L` 立刻触发 AI 解答与追问；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

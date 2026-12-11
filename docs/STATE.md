# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- AI Key 改存本机 0600 私有文件（2026-12-11，`Sources/AIService.swift`、`Sources/ContentView.swift`、`Sources/Localization.swift`）：将 DeepSeek API Key 从登录钥匙串迁至 `~/Library/Application Support/ACdian/ai-key`（权限 `0600`，不进 iCloud/Git/备份），彻底消除 ad-hoc 重签名后反复弹出 macOS 钥匙串密码框的问题。
- 玫瑰粉和谐三色板与 0.5px 留白（`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`Resources/comments.js`）：柔和暖淡粉高亮 + 莫兰迪烟紫批注 + 静谧黛蓝 DeepSeek 标识，修复鲸鱼 SVG 裁切；`⌘L` 普通批注、`⌘E` DeepSeek 待输入问答框、`⇧⌘E` 行内代码。
- 折叠式设置面板、去 `#tag` 胶囊、沉浸阅读全屏淡入淡出、Apple Books 微动效、「继续阅读」、思源宋体 + New York 排版、顶栏紧贴模块条、单列书刊清单、英文单词补全（`→`）与拼写红线、本地每日与每周日 Google Drive 备份均已落地。

## 下一步

- 在 ACdian Mac 端确认设置面板与 `⌘E` 调用零弹窗、Model 设为 `deepseek-flash`；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

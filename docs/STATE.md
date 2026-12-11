# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 玫瑰粉和谐色板与 0.5px 高亮/选中留白（2026-12-11，`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`Resources/comments.js`）：将刺眼的亮黄批注划线与亮蓝 AI 标识重构为与玫瑰粉 `#D93B86` 同系和谐的莫兰迪「淡粉高亮 `#F9D8E7` + 烟紫藕荷批注 `#846B96` + 静谧黛蓝 AI `#5A6B94`」三色板（同步适配深色主题）；选中、高亮与批注划线内边距统一收紧至 `0.5px`。
- 批注与 DeepSeek 问答分流（`⌘L` 普通批注、`⌘E` DeepSeek 待输入问答框、`⇧⌘E` 行内代码）、折叠式设置面板与内置「测试」按钮、去 `#tag` 胶囊、沉浸阅读全屏模式、Apple Books 微动效与「继续阅读」均已落地。
- 思源宋体 + New York 统一排版、顶栏紧贴式模块条、全模块单列清单、英文单词补全（`→`）与拼写红线、本地每日与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在设置中确认 AI Model 填为 `deepseek-flash`，核验新三色板与 `0.5px` 留白手感；按需同步打 iOS TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 行内数学公式防重叠与点击态修复（2026-12-11，`Resources/live-editor.js`、`Resources/live-editor.css`）：`.cm-inline-math` 改为 `inline-block` 且清除列表悬挂 `text-indent`，`keepWords` 跳过公式区间，彻底解决任务/列表行内多个 KaTeX 化学式/公式叠字错位；单击或光标贴边不再展开源码，仅双击公式进入 LaTeX 编辑态。
- 侧栏搜索层级与降噪重构（2026-12-11，`Sources/ContentView.swift`）：增加 `全部 / 文件名 / 正文提到` 过滤胶囊；标题命中高亮关键词，正文命中可折叠并清洗 Markdown 符号。
- 阅读器与工作台书刊化改版（2026-12-11，`Resources/light.css`、`Resources/reader.css`、`Resources/live-editor.css`、`Sources/ContentView.swift`、`Sources/WorkspaceView.swift`）：`#FAF9F6` 暖纸底、炭灰行内代码、杂志三线表与双栏工作台卡片。
- 待办项勾选自动折叠、iPhone 主框架、对照抽屉与知识网络均已落地。

## 下一步

- 在 ACdian Mac 端打开 Teaching 题库核验多公式行排版与点击态；如需 iOS 同步本轮改版与修复可打 TestFlight 包。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

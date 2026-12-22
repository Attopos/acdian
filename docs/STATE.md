# 状态

更新：2026-12-22

## 现在

Mac 和 iOS / iPadOS 版 **1.9.8**（TestFlight 最新已上传 **1.9.8 Build 1**）。
- **EPUB 排版与明暗主题升级**：英文书按 Apple Books 标准对齐（默认 Georgia、`1.70` 行距、`0%` 字距词距、左对齐、手机 22px 舒展边距）；中文正文恢复纯净 `font-weight: 400`、彻底移除 `-webkit-text-stroke` 人工描边并修正 `@font-face` 字重为 `400`（解决 Light/Dark 下过粗发糊）；阅读器顶栏新增一键 Light/Dark 切换按钮并修复设置页主题按钮在 `Form` 内被串扰的 bug；合并上游高亮与原生工具栏修复（`d677942`、`8d619f3`）。
- **iOS 设置页统一**：统一设置页系统图标为 ACdian 粉色与 22pt 对齐，修复 `Form` 内外观/图标切换按钮的 `.borderless` 样式。
- **iPhone 主页与每日卡片**：两列等高无数量模块卡片 + 顶部续读条 + 120fps 零重绘下拉搜索 + 主页 0ms 缓存瞬开 + ACdian 曲线字标手绘加载动效；每日卡片统一复用正文 live-editor 渲染管线；完整 `ACdianShare` 系统分享扩展。

## 下一步

- 通过 TestFlight 1.9.8 Build 1 验收中英文 EPUB 排版、阅读器明暗一键切换与统一设置页图标。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

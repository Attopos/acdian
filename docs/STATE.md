# 状态

更新：2026-12-22

## 现在

Mac 和 iOS / iPadOS 版 **1.9.8**（TestFlight 最新已上传 **1.9.8 Build 1**）。
- **实时编辑器系统性排雷加固**：修复 `rich-table.js`、`live-editor.js`、`comments.js` 中 17 个编辑/删除/光标/IME 边界问题——包括空表格行与仅表头表格的 `Backspace`/`Delete` 删除、跨格选中删除对象引用失效、表格加粗内按回车劈裂表格、表格边界删破竖线、代码块在文末/文首困住光标及紧贴围栏删破、分割线/无标题 Callout/`# **粗体**`/`- **粗体**`/`>[!note]` 退格异常、缩放图片删除残留 `20]]`、IME 下输入 `|` 或 `Escape` 串扰、切页批注 `documentID` 错位与刷新清空回复草稿。
- **EPUB 排版与明暗主题升级**：英文书按 Apple Books 标准对齐（默认 Georgia、`1.70` 行距、`0%` 字距词距、左对齐、手机 22px 边距）；中文正文恢复纯净 `font-weight: 400` 去人工描边；阅读器顶栏一键 Light/Dark 切换；设置页图标颜色统一。
- **iPhone 主页与每日卡片**：两列等高无数量模块卡片 + 顶部续读条 + 120fps 下拉搜索 + 主页 0ms 缓存瞬开 + ACdian 曲线字标手绘加载动效；每日卡片统一复用正文 live-editor 渲染管线；完整 `ACdianShare` 系统分享扩展。

## 下一步

- 验收 Mac / iPhone 实时编辑器表格、代码块、Callout、分割线与中文输入法编辑手感；按需发 TestFlight 1.9.9。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

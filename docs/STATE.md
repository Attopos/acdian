# 状态

更新：2026-12-24

## 现在

Mac 和 iOS / iPadOS 版 **1.9.9**（TestFlight 最新已上传 **1.9.9 Build 1**）。
- **外部文章一键剪藏脚本**：新增 `scripts/clip.py`（纯 Python stdlib + `curl`，支持公众号与通用网页，自动并发下载封面/正文图片至 `Attachments/` 并生成无重复 H1 的 ACdian Markdown），已用公众号文章试点入库。
- **实时编辑器系统性排雷加固**：修复 `rich-table.js`、`live-editor.js`、`comments.js` 中 17 个编辑/删除/光标/IME 边界问题。
- **EPUB 排版与 iPhone 主页**：英文书对齐 Apple Books 标准、中文正文去描边、顶栏 Light/Dark 切换、120fps 下拉搜索与完整 `ACdianShare` 系统分享扩展。

## 下一步

- 评估是否将剪藏流程进一步下沉到 iOS `ACdianShare`（分享链接直接后台抓全文+图）或 Mac 快捷指令 / Raycast 一键剪藏。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

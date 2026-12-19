# 状态

更新：2026-12-19

## 现在

Mac 和 iOS / iPadOS 版 **1.9.5**（TestFlight 最新已上传 **1.9.5 Build 1**）。
- **全端设置页与信息呈现极简重构**：遵循「从最简出发、每项皆问不加可不可以」原则，Mac 设置重做为 `520×430` 单栏顶栏 3 Tab（`通用`/`AI`/`快捷键`）+ 分组键值卡片，iOS 设置重做为原生 `.insetGrouped` 列表 + `NavigationLink` 推入式 AI / Prompts / 高级子页；统一替换为官方原版 DeepSeek 鲸鱼与 Gemini 四色四角星矢量标，清理双端废纸篓、反链、附件、空模块、搜索与书架里的冗余说明文案与重复标题（完整保留贴纸库、小盲盒、Flash Card、EPUB 阅读器）。
- **AI 安全与防连点**：Gemini 改走 `x-goog-api-key` 请求头；`AIKeychain` 跨端同步 `Config/ai-key` 与 `Config/gemini-key`；新增语音按钮 0.35s 节流 + 180s 自动停录兜底及全端 AI 请求并发防重入锁。
- **Flash Card 语音录入、全局下拉搜索与全端动画化**：iOS 点按录/停语音直接以正文作标题、接入 Gemini 原生 `.m4a` 转写与按需 `✨` 反馈；搜索改为全局下拉呼出；全端去除冗长文字提示改用微动效与静默图标。
- **EPUB 高亮、字体防闪、单击翻页与 `Reader/` 书摘**：修复单击连翻两页与动画中断、`buildUniformRects` 合并去多余边框、`font-display: block` 首帧防闪、自动书摘直写 `Reader/<书名>.md`。
- **EPUB 阅读器与微内核架构优化**：`b1:` 指纹主键、`EPUBArchiveIndex` 三章滑动窗口、`DocumentKernel` 微内核与 `TieredSearchEngine`（热 LRU + SQLite FTS5 trigram）。
- **随机旧笔记盲盒**：跨端 [BlindBox.swift](Sources/BlindBox.swift)（14 天冷却去重、3D 翻牌、不跳过无正文短句）。

## 下一步

- 验收新版 Mac / iPhone 设置页与全端精简后的信息呈现；按需决定是否升版发 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

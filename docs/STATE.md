# 状态

更新：2026-12-19

## 现在

Mac 和 iOS / iPadOS 版 **1.9.4**（TestFlight 最新已上传 **1.9.4 Build 2**）。
- **双引擎 AI 设置重构**：Mac 与 iOS 设置页改为默认收起的厂商卡片（DeepSeek / Gemini 各自独立渐变 Logo、状态指示点、展开展示 API Key / 模型快捷预设 / Base URL / 测试连接 / 场景 Prompt 编辑器）；`AIKeychain` 泛化为按名称跨端同步 `Config/ai-key` 与 `Config/gemini-key`，Gemini 语音转写默认升级 `gemini-3.8-flash` 并接入自定义语音转写 Prompt。
- **Flash Card 语音录入、全局下拉搜索与全端动画化**：iOS 点按录/停语音直接以正文作标题、接入 Gemini 原生 `.m4a` 音频转写（离线/无 Key 自动回落 Apple Speech）与按需 `✨` AI 反馈；搜索改为全局下拉呼出；全端去除冗长文字提示改用微信气泡波形、3D 翻牌与脉冲呼吸动画。
- **EPUB 高亮、字体防闪、单击翻页与 `Reader/` 书摘**：修复触摸合成 `mouseup` 导致的单击连翻两页与动画中断；`buildUniformRects` 排序合并与行间钳位并去多余边框；`@font-face` 改 `font-display: block` + `ac-font-loading` 首帧淡入消除打开字体闪烁；自动书摘直写 `Reader/<书名>.md`（Readwise Reader 风格）。
- **EPUB 阅读器与微内核架构优化**：改用 `b1:` 内容指纹主键 + 语义锚点（按 `bookID` 独立防抖、`max(local, iCloud)` 合并及旧路径迁移）；`EPUBArchiveIndex` 按需解压 + 三章滑动窗口（`__acdian_reader__.html`）+ 图表抗跳变/尾页校验；双端会话化快速连翻与 Metal 0.03s 预热/未命中瞬切降级；落地 `DocumentKernel` 插件微内核与 `TieredSearchEngine`（热 LRU + 系统 SQLite FTS5 trigram 书内/全库搜索）。
- **随机旧笔记盲盒**：跨端 [BlindBox.swift](Sources/BlindBox.swift)（14 天冷却去重、3D 翻牌、不跳过无正文短句、去除空正文文字提示）。

## 下一步

- 在设置中填入 Google AI Studio 免费项目 `ACdian` 的 Gemini Key 后，跑完 3 模型语音/改写测评对比。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

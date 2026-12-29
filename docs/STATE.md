# 状态

更新：2026-12-29

## 现在

iOS / iPadOS 版 `1.10.2`（待发 Build `2`）已升级端侧语音速记前端（`iOS/VoiceCapture.swift`）：
- **先 NS + AEC 硬件降噪**：语音速记切换至 `.playAndRecord` + `.voiceChat` 并启用 `AVAudioEngine.inputNode.setVoiceProcessingEnabled(true)`（异常硬件路由自动回退 `.record` / `.measurement`），显著提升户外与嘈杂环境拾音信噪比。
- **64 词硬上限动态热词配额**：`VoiceCapture.buildBoundedContextualStrings` 将基础词表与当前打开笔记及近期 40 篇笔记标题/模块名去重合并并硬限 64 词注入 `SFSpeechRecognizer.contextualStrings`，避免大词表稀释解码概率。
- **近期已合入**：单页编辑器恢复 `.standardEdit` 复制粘贴菜单、无框活纸动效、端侧异步剪藏与顶部 TL;DR 管线。

## 下一步

- 按需执行 `./testflight.sh` 发布 iOS / iPadOS `1.10.2 Build 2` 到 TestFlight 验证真机户外降噪与动态热词识别效果。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

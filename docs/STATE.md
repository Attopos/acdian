# 状态

更新：2026-12-19

## 现在

Mac 和 iOS / iPadOS 版 **1.9.2**（TestFlight 最新已上传 **1.9.2 Build 6**）。
- **AI 场景 Prompt 分区与 Settings 折叠配置**：在 `AIService.swift` 新增 `AIScenario`（批注问答 / 页面摘要 / 模块导览 / 语音整理），按场景独立管理默认 Prompt 与采样温度；语音整理 Prompt 明确区分「意图还原 + ASR 纠错」与「自动写注（`---NOTES---`）」。Mac 与 iOS 设置页 AI 区统一收口为默认折叠的「场景 Prompt」入口，展开后可按场景切换编辑与单独恢复默认（iOS 设置页补齐 API Key 配置）。
- **iPhone 无侧栏导航对齐 Mac**：`sizeClass == .compact` 改用单层 `NavigationStack`（`IOSCompactWorkspace`），彻底移除旧侧栏文件树和「主页」入口，点击任意模块直达模块首页并支持原生左滑回退。
- **Books 电子书首屏防白屏与加载加速**：`EPUBSchemeHandler` 后台注入 HTML、仅加载当前字体并预热缓存，统一 HTML v3 预包壳层与图片懒加载，`IOSEPUBReaderScreen` 首帧就绪前保留纸面加载态并淡入。

## 下一步

- 按需上传新版 iOS TestFlight 构建并在真机验证 iPhone 导航、Books 加载与设置页分场景 Prompt。
- 按需对 `Arena` 首页做精简 3 组结构以及后续统一整理各模块文章分类。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

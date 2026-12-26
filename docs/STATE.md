# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.1**（已完成全端「无框活纸动效」与纸面无缝融合优化，Mac 已安装最新构建，iOS / iPadOS 全量编译通过）。
- **无框活纸反馈与纸面融合**：重制 `anim-birds` 4 帧序列去除厚重玫红实心方块（保留手绘炭黑旋涡群鸟 + 一只玫红领头鸟与旋涡心点缀）；全端沸腾线动画、丝网插画与干刷笔触在浅色模式下以 `.multiply` 正片叠底吃进棉纸纤维，纯动画 Toast 零底块直落纸面，带文字浮层改为无边缘渐隐椭圆薄雾 `ACSoftPaperMist`；Mac 左侧模块抽屉顶部对齐顶栏底线并与右侧大纲抽屉对称，拓宽至 `276pt` 消除模块名截断。
- **端侧异步剪藏 + 顶部 TL;DR 管线**：`ShareClipPipeline.swift` + `AIScenario.shareTLDR`（180–260 字因果过程摘要、轻量快模型自动路由与 DeepSeek→Gemini 回退）配合 App Group + 后台 `URLSession` 支持 Mac 休眠可用的微信后台接力，全端支持首页 `⌘V` 盲贴、切窗嗅探、`⇧⌘V` 浮层、拖放与 `acdian://clip`。

## 下一步

- 体验 Mac 端最新无缝纸面动效与剪藏链路，满意后可按需发 TestFlight `1.10.1 Build 2` 到 iPhone 实测。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

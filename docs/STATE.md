# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.1**（已完成全端「无框活纸动效」系统重构，Mac 已重新构建安装，iOS / iPadOS 全量编译与 74/74 JS 测试通过）。
- **无框活纸反馈体系**：macOS、iOS/iPadOS、分享扩展与 WebView 全面拆除外框、硬投影与冗余状态文案，将 Toast、剪贴板嗅探条、下拉搜索、拖放区、开书/图片/附件/分屏加载、复制反馈、返回定位与 Share Extension 回执替换为直接印于纸面（辅以无边框极淡纸色光晕保证可读性）的 Nano Banana 沸腾线动画与干刷勾/下划线；仅真实错误保留无框玫红左竖线提示。
- **端侧异步剪藏 + 顶部 TL;DR 管线**：`ShareClipPipeline.swift` + `AIScenario.shareTLDR`（180–260 字「动因→过程→结果」因果摘要、自动轻量模型与 DeepSeek→Gemini 回退）配合 App Group + 后台 `URLSession` 实现 Mac 休眠可用的微信后台接力，全端支持首页 `⌘V` 盲贴、切窗嗅探、`⇧⌘V` 浮层、拖放与 `acdian://clip`。

## 下一步

- 体验新无框活纸反馈与剪藏链路，如确认满意可按需发 TestFlight `1.10.1 Build 2` 到 iPhone 实测。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（已推送 TestFlight Build `4`）：
- **截屏建日程（方案 A：原位预览 + 按需分字段手改 + 混合规则兜底）**：
  - `Sources/CalendarCapture.swift` 改为 `ForegroundContinuableIntent`：轻点背面不离开当前 App，顶部直接展示拆好字段的预览（含重复日程预警）与「直接写入日历 / 打开 ACdian 修改字段」二选一；仅点「修改字段」时才按需拉起 ACdian 弹 [CalendarDraftSheet.swift](Sources/CalendarDraftSheet.swift) 逐项手改（标题 / 真实苹果日历分组 / 开始结束时间 / 地点 / 链接 / 提醒 / 重点·人物·凭证·准备拆分备注）。
  - 确定性规则与轻量 AI 互补：OCR 阶段按坐标剔除顶部状态栏时钟/电量噪声、确定性补全 URL、真实 `EventKit` 去重、`MapKit` 坐标绑定，并在无网或 API 异常时自动降级 `NSDataDetector` 离线规则提取。

## 下一步

- 在 iPhone 更新 TestFlight `1.10.3 Build 4` 实测原位确认直写与按需拉起 ACdian 分字段编辑页（无需重配现有快捷指令）。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

# 状态

更新：2026-12-29

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（已推送 TestFlight Build `2`）：
- **截屏一键建苹果日程全字段增强（AppIntents）**：`Sources/CalendarCapture.swift` 支持快捷指令上一步输出自动直连（`inputConnectionBehavior: .connectToPreviousIntentResult`），升级为 `Full Access` 读取用户真实苹果日历分组喂给 DeepSeek 自动归类，并通过 `MapKit`（`MKLocalSearch` + `EKStructuredLocation`）自动绑定线下地点地图坐标与出发时间提醒，同步完整填充 `location` / `url` / `alarms` / `availability` / `recurrenceRules` / `timeZone` / `notes`。
- **端侧语音速记升级**：`iOS/VoiceCapture.swift` 启用 NS+AEC 硬件降噪与 64 词硬上限动态热词配额；单页编辑器恢复 `.standardEdit` 剪贴菜单。

## 下一步

- 在 iPhone 更新 TestFlight `1.10.3 Build 2`，点亮快捷指令里 `图片 → Screenshot` 的连接，进 ACdian「设置 → 通用 → 日历」升级完全访问权限即可实测全字段归类与地图地点。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

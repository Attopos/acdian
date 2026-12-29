# 状态

更新：2026-12-29

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（已推送 TestFlight Build `3`）：
- **截屏一键建苹果日程（字段拆分 + 真实日历去重）**：`Sources/CalendarCapture.swift` 将 `title` 硬控为极简重点（≤18 字），备注拆为「重点 / 人物 / 凭证 / 准备」独立短行并同步输出分字段结果横幅；写入前查询苹果日历同时间窗（±15min）并按标准化标题相似度、链接与会议号综合去重，避免重复建单；支持快捷指令直连、苹果日历分组自动归类与 `MapKit` 地点定位。
- **端侧语音速记升级**：`iOS/VoiceCapture.swift` 启用 NS+AEC 硬件降噪与 64 词硬上限动态热词配额；单页编辑器恢复 `.standardEdit` 剪贴菜单。

## 下一步

- 在 iPhone 更新 TestFlight `1.10.3 Build 3` 实测分字段排版与重复截屏去重效果。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

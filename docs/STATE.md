# 状态

更新：2026-12-29

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（已发布 TestFlight Build `1`）：
- **截屏一键建苹果日程（AppIntents）**：新增 `Sources/CalendarCapture.swift`（`CreateCalendarFromImageIntent` / `CreateCalendarFromTextIntent`），后台静默运行（`openAppWhenRun = false`），本地 `Vision` OCR（含 2200px 内存安全缩图与阅读顺序行重组）→ 复用 ACdian 现有 DeepSeek Key（自动回退 Gemini，内置 14 天日期/星期对照表防相对时间算错）→ `EventKit` 仅写入模式直落 Apple Calendar 并返回顶部横幅摘要；iOS 设置通用页补齐「日历」一键授权入口。
- **端侧语音速记升级**：`iOS/VoiceCapture.swift` 启用 NS+AEC 硬件降噪与 64 词硬上限动态热词配额；单页编辑器恢复 `.standardEdit` 剪贴菜单。

## 下一步

- 在 iPhone 安装 TestFlight `1.10.3 Build 1` 后，建一个 2 步快捷指令（`截屏` → `ACdian: 从图片创建日程`）并绑定「轻点背面两下」或操作按钮。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

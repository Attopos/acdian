# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新修复；iOS 已推送 TestFlight Build `4`）：
- **修复模块首页目录行幽灵选中态**：移除 `ModuleHomeView` / `WorkspaceView` 中把 `lastReadPage` 绑定为 `EditorialIndexRow` 常驻选中（玫红底线+圆点）的逻辑——最近阅读页仅由右上角续读票根承载，目录列表保持干净无默认选中，仅在悬停时划出炭墨细线。
- **截屏建日程（方案 A：原位预览 + 按需分字段手改 + 混合规则兜底）**：`ForegroundContinuableIntent` 原位展示拆分字段与重复预警，支持直接写入或按需拉起 [CalendarDraftSheet.swift](Sources/CalendarDraftSheet.swift) 全字段手改，含 OCR 坐标去噪、真实 `EventKit` 去重、`MapKit` 定位与 `NSDataDetector` 离线降级。

## 下一步

- 在 iPhone 更新 TestFlight `1.10.3 Build 4` 实测截屏建日程原位直写与分字段编辑页。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

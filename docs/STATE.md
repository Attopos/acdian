# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS 全量编译通过）：
- **彻底移除全端 Last Read / 续读票根体系**：删除 macOS（`ModuleHomeView` / `WorkspaceView` `ContinueReadingRow`）与 iOS/iPadOS（`IOSModuleHomeView` 票根、`IOSLauncherView` `compactResumeStrip` 与 `ResumeTarget`）的继续阅读入口、对应票根图形 `ACScallopedTicketShape` 以及 `AppModel`（`lastPageByModule` / `lastOpenedMarkdown`）与 `BookStore.latestProgressRecord` 状态追踪。
- **截屏建日程（方案 A：原位预览 + 按需分字段手改 + 混合规则兜底）**：`ForegroundContinuableIntent` 原位展示拆分字段与重复预警，支持直接写入或按需拉起 [CalendarDraftSheet.swift](Sources/CalendarDraftSheet.swift) 全字段手改（TestFlight Build `4` 已上传）。

## 下一步

- 实际体验干净无续读票根的模块首页，以及 iPhone TestFlight `1.10.3 Build 4` 截屏建日程流程。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

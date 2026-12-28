# 状态

更新：2026-12-28

## 现在

Mac 和 iOS / iPadOS 版准备发布 **1.10.2** patch（`project.yml` 已升至 `1.10.2` Build `1`，`build.sh` 已同步）：
- **修复 iOS/iPadOS 单页复制粘贴编辑菜单消失**：`iOS/EditorHost.swift` 的 `MenuFreeWebView` 增加 `allowsStandardEdit` 开关（仅 `EditorHost` 开启），恢复单页与分屏编辑器的系统 `.standardEdit` 气泡（剪切/复制/粘贴/选择/全选），继续屏蔽查询/分享/自动填充等其余系统杂项。
- **近期已合入**：无框活纸动效与纸面融合、端侧异步剪藏 + 顶部 TL;DR 管线、列表/导轨三态区分。

## 下一步

- 在 Mac 上拉取 `main` 后执行 `./testflight.sh` 发布 iOS / iPadOS `1.10.2 Build 1` 到 TestFlight（如需同步更新 Mac 版执行 `./install.sh`）。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

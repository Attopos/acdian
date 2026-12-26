# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.0**（TestFlight 已上传 **1.10.0 Build 1**；Mac 本机已安装最新极简抽纸与印刷物版）。
- **零抖动选中、移除手指图标与抽纸动效**：彻底删除 `collage-hand-point.png` 与 `ACTornPaperBackground` 3D 抖动/倾角/横向位移；全端左右抽屉与浮层从三折纸切换为“从书页边槽抽出一张纸”动效（`ACPaperPullOutDrawer` + `ACSlotClipShape` 非对称裁切保影不切边）。
- **设置面板重构与风格统一**：macOS 设置扩至 `640×480`（左侧栏 `168pt` 不截断），移除黑底 `SETTINGS` 框、`signal-wave` 杂图、`v1.10` 硬编码与原生 Aqua 弹窗；双端语言切换统一为 `中文 / EN / ES` 纸质分段条，iOS 去除假 `A` 图标与 68pt 眼球并修复暗黑选态对比度与返回热区。
- **全端激进减字与印刷物时间戳**：`.cm-date-stamp` 与原生 `ACDateStamp` 告别粉色斜圆邮戳，统一为水平排版黑白活版印刷眉标（双细线 + 4px 玫红套准点）；全端激进裁撤 60+ 处双语冗余眉标、空态说教、快捷键底栏与重复按钮文案，保留 71 枚有效印刷与 4×4 关键帧素材。

## 下一步

- 实际体验 Mac 版与真机的新抽纸动效、设置面板、印刷物时间戳与极简去字界面，确认是否有需要回调的少量提示文字后可发 `1.10.0 Build 2` TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

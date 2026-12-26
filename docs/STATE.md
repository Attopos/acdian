# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.1**（已发布 patch `1.10.1`：Mac 本机已安装 `/Applications/ACdian.app`，iOS / iPadOS 已上传 TestFlight `1.10.1 Build 1`）。
- **列表悬停克制重构**：移除首页/工作区/废纸篓/反链/已放置组件列表行的灰底色块、粉色偏置小方块与弹出式玫红 `↗` 块，改为无底色纯排印悬停（`1.5pt` 玫红细底线 + 图标轻染玫红 + 清晰黑墨字）。
- **iOS & iPadOS 全面对标 macOS**：
  - 恢复 iOS 编辑器暖衬线正文与海报标题一致性；将 `AISummaryOverlay` 跨端化并接入 iPhone/iPad 页面与模块 AI 总结；iPad 补齐 EPUB `双页 / 单页 / 滚动` 渲染模式切换、左缘抽纸目录/笔记侧栏、右缘抽纸大纲/JD/反链抽屉、书库拖放导入与书名重命名、工作区双栏分组、启动页续读票根与左侧单色分类栏。
  - 统一全端 `44×44pt` 触控热区、零缝纸质设置分段条、极简纯图标顶/底栏、安静 `%` 进度与独立对抗审查定位的 9 项边界问题（iPad 搜索抢焦、语音 AI 反馈防复述、抽纸暗黑主题与底部安全区、书名重命名防丢失、跨 App 拖放安全沙盒等）。

## 下一步

- 在 iPhone / iPad TestFlight `1.10.1` 与 Mac 本机实测整套新视觉、抽纸动效与跨端一致性，按反馈继续微调。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

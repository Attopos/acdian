# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.0**（TestFlight 已上传 **1.10.0 Build 1**；Mac 本机已安装最新 Signal AI × 巴塞罗那孔版海报版）。
- **暗黑底色协调与全端 77 枚印刷/关键帧素材**：Dark Mode 升级为暖深李炭纸 `#151114`（浮层 `#1D171B`）配高亮孔版玫红 `#FF3B8A` 与生棉白墨 `#EFE9DC`（对比度 14.8:1）；Light Mode 为粗粝生棉纸 `#EFE9DC` 配 `#D81B68`（填充反白字 `#FDFAF4`）。
- **Nano Banana 4×4 手绘关键帧沸腾线动效与海报级排版**：新增 4 套 4 帧手绘沸腾线序列动画（`anim-leap` / `anim-eye` / `anim-pages` / `anim-birds`，双模式共 32 帧，共享联合边界框零抖动抠像）与 4 幅双色丝网剪影（`signal-hands` / `portal` / `stack` / `wave`，共 8 张）；全端启用紧字距厚重陶土海报标题 `ACPosterTitle`（含孔版错位套印回落动画）、`ACSpriteLoopView`（按可见性与 Reduce Motion 自动休眠）及 `ACSignalArtwork`。
- **三折 3D 手风琴折纸侧边栏与对抗审查清零**：保留零缝 `ACAccordionPaperUnfold` 三折侧边栏与真撕纸动效，并通过独立对抗审查修复 10 项细节（移除整列表背景复制、修正盲盒背面帧休眠、补齐 EPUB/浅色按钮对比度与无障碍隐藏）。

## 下一步

- 实际体验 Mac 版与真机暗黑/浅色下的新海报排版、沸腾线动画节奏及粗粝纸噪点，确认后可发 `1.10.0 Build 2` TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

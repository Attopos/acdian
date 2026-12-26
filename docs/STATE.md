# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.0**（TestFlight 已上传 **1.10.0 Build 1**；Mac 本机已安装最新三折纸展开版）。
- **三折 3D 手风琴折纸侧边栏与极简去装饰**：全局移除 `collage-flourish.png` 等角落装饰；左右侧边栏（模块栏 & 大纲栏）升级为真实三折 3D 手风琴折纸展开（`ACAccordionPaperUnfold`，零缝透视投影 + `+θ / -θ / +θ` 山谷折面动态明暗受光，展开落平后无缝切回实时滚动交互，收起时沿折痕折回边沿）。
- **全端 37 枚印刷素材与高对比反白体系**：清除全部装饰性 `//` 眉标与黑底侧栏块，全部玫红按钮/徽章/撕纸条统一为深孔版玫红底配暖纸白反白字（对比度 5.45–5.62:1）。

## 下一步

- 确认是否按新参考的巴塞罗那文化海报风格（当代孔版套印 × 瑞士极简巨字排版 × 概念半调拼贴）做下一阶段全站视觉升维，并同步发 `1.10.0 Build 2` TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

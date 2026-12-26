# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.0**（TestFlight 已上传 **1.10.0 Build 1**；Mac 本机已安装最新精修版）。
- **全端先锋出版物视觉与交互精修**：全局移除 `+ LIBRARY // READING STACK` 等无用 `//` 装饰眉标与冗余页脚；侧边栏由硬板翻门升级为**揉皱纸张舒展平复**动效（多向收缩回弹 + 动态折面光影），页眉去除黑底 `INDEX` 大块只留克制标题；全局以契合 ACdian Logo 丝滑曲线的流体玫红笔触 `collage-flourish.png` 替换所有尖刺爆炸星；全部玫红底按钮/标签/撕纸条改用高对比度深孔版玫红（`ACPalette.accentFill`）配纸白反白字（`ACPalette.onAccent`，WCAG AA ≥ 5.45:1）。
- **38 枚 Nano Banana 印刷素材双端齐全**：全量覆盖生棉/炭黑纸底、真实纤维撕纸、半调拼贴、干刷下划线与勾选、橡皮章、微磁带、藏书票、盲盒卡背及流体曲线笔触。

## 下一步

- 验收 Mac 新版侧边栏揉纸展开、极简页眉、反白玫红按钮与流体曲线点缀；按需发一版 `1.10.0 Build 2` TestFlight 同步本次 4 项精修至真机。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

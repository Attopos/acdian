# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.10.0**（TestFlight 已上传 **1.10.0 Build 1**）。
- **全端先锋出版物（Avant-Garde Print Zine）体系全面对齐**：`Resources/print/` 扩充至 **38 枚** Nano Banana 绿幕抠像透明素材（新增钢笔尖滴墨、布纹放大镜、凸版墨辊、木柄印泥章、老式微磁带、木刻藏书票、盲盒菱形卡背与深浅干刷勾选）；全站统一 95/5 生棉纸/炭黑暗房 + 孔版玫红视觉与纸张物理交互。
- **macOS / WebView / iOS / iPadOS / 分享扩展全量收口**：macOS 补齐全局盖章回执 Toast、无边框 3D 翻牌盲盒、暗房图片查看器、书脊折痕分屏与废纸篓两段恢复动效；WebView 全量去 SaaS 圆角/毛玻璃并上线干刷勾选框、移动端自适应日期圆章与 Metal 翻页棉纸肌理；iOS/iPadOS 补齐零白屏冷启、模拟磁带录音纸条、全通书架层板、手撕筛选条与分享扩展盖章收据。

## 下一步

- 在 iPhone / iPad TestFlight 安装体验 `1.10.0 Build 1` 全套新动效、素材与交互手感，根据真机反馈微调。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

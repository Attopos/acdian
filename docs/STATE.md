# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.9.10**（TestFlight 已上传 **1.9.10 Build 1**）。
- **全仓五大板块系统性加固**：核心存储/同步/FTS5 搜索、EPUB/PDF/实时编辑器、工作台/AI 语音/分享扩展与双端壳 60+ 文件修复已合入。
- **真实撕纸、半调拼贴与纸张物理动效出版物体系（29 枚 Nano Banana 素材）**：`Resources/print/` 现含 29 枚绿幕抠像透明素材（真实纤维撕纸边/条、半调摄影拼贴、干刷玫红下划线、长方/圆形做旧橡皮章、拉丝银回形针）；统一顶栏页签与书库入口基线、移除 Markdown 页多余丝带书签、全站日期统一为做旧盖章（含编辑器圆章与原生方章）、补齐真实撕纸选中撕裂动效（含方向自适应与白边纤维闪光）与双侧 3D 折纸展开侧栏。

## 下一步

- 真机体验撕纸动效、折纸展开侧栏、统一顶栏与做旧盖章视觉；按需升版本号（重置 `CURRENT_PROJECT_VERSION` 为 `"1"`）发新 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

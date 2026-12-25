# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.9.10**（TestFlight 已上传 **1.9.10 Build 1**）。
- **全仓五大板块系统性加固**：核心存储/同步/FTS5 搜索、EPUB/PDF/实时编辑器、工作台/AI 语音/分享扩展与双端壳 60+ 文件修复已合入。
- **真实撕纸与半调拼贴实体出版物重构（Zine Collage + Photographic Torn Paper）**：以 17 枚 Nano Banana 绿幕抠像摄影级素材（`Resources/print/`，含真纤维毛边撕纸侧栏边缘、玫红/炭黑/生棉撕纸条、半调摄影拼贴剪纸与手绘胶带/星爆/箭头）升级双端体验；双侧抽屉改用多层真实撕纸边（移除机械指针与游标尺），书库重铸为立于建筑感展架的实体精装书（书脊压痕 + 侧面书口纸页 + 夹书丝带），书库入口迁至顶栏左上并清零全站冗余计数与乱排序号。

## 下一步

- 真机体验真实撕纸侧栏、实体书库与半调拼贴新版 UI；按需升版本号（重置 `CURRENT_PROJECT_VERSION` 为 `"1"`）发新 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

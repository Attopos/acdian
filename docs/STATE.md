# 状态

更新：2026-12-26

## 现在

Mac 和 iOS / iPadOS 版 **1.9.10**（TestFlight 已上传 **1.9.10 Build 1**）。
- **全仓五大板块系统性加固**：核心存储/同步/FTS5 搜索、EPUB/PDF/实时编辑器、工作台/AI 语音/分享扩展与双端壳 60+ 文件修复已合入。
- **先锋独立出版物与实体纸质交互（Print Zine + Paper Physics）**：接入 Nano Banana 生成的 2× Retina 无缝生棉纸/暗房炭黑纸纹与 4 张孔版黑墨点缀玫红手绘插画（`Resources/print/`，Mac 与 iOS 同步打包）；全站落地模切梯形页签、120FPS 滚动丝带书签、右侧 3D 折页游标目录、左侧压印刻度轮盘与撕纸条、随悬链线垂度对齐的挂线磨损海报书库、穿孔拉扯续读票根、盲盒 3D 发牌、贴纸橡皮章落印与撕起拖影、iOS Pocket Edition，并全面清除冗余计数徽标保持极简。

## 下一步

- 真机体验实体出版物新版交互与纸张动效；按需升版本号（重置 `CURRENT_PROJECT_VERSION` 为 `"1"`）发新 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

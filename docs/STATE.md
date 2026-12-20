# 状态

更新：2026-12-21

## 现在

Mac 和 iOS / iPadOS 版 **1.9.6**（TestFlight 最新已上传 **1.9.6 Build 1**）。
- **iOS Share Extension（`ACdianShare`）与全链路加固**：支持从微信/文件/Safari 系统分享面板直入书库与 `wandering-wondering/`，内置黑粉品牌专属动效；修复微信 `.pic_hd` 魔数归一化为 `.jpg/.png`、纯图片静默入 `Attachments/`、未下载 iCloud 文件协调读、`.icloud` 占位符去重防覆写、`Documents/Inbox` 临时副本清理、多附件单点容错、长中文名 180B 截断防 `ENAMETOOLONG` 与 120MB 内存安全兜底。
- **书库 & EPUB/PDF 阅读器系统性排雷**：修复加载失败/下载中无返回键死胡同、未下载 iCloud 进度/高亮 sidecar 覆写清零、未下载 iCloud 书籍不可见与封面刷新、`WKWebView` 后台被杀白屏自愈、冷启动进度同步、`BookItem.id` 重复冲突、滑屏翻页与高亮坐标错位、点按/拖动手势竞态、双页跨章卡住、字体快调位置漂移、`.mincho` 回退、PDF 切换残留与查找栏误弹，以及 iPad 自适应列宽。
- **iOS 交互打磨**：移除 44pt 拦截层恢复 Library 返回与 `+`；书库与主界面统一原地撑开的 Spotify 风格下拉搜索栏；书库导入呼吸占位动效；书库/素材库/垃圾桶/阅读器自动隐藏语音悬浮按钮。

## 下一步

- 在 iPhone / iPad 通过 TestFlight 1.9.6 Build 1 实测分享链路与书库阅读体验。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

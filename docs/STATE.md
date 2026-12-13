# 状态

更新：2026-12-14

## 现在

Mac 和 iOS / iPadOS 版 **1.9.1**（跨端视觉与核心能力对齐、冗余代码清理、iPad Teaching 手写批注落地）。
- **三端统一体验与核心差异分工**：
  - 统一暖羊皮纸黑/浅色板、纸张噪点纹理（`PaperSurface`）与衬线书刊排版（`Font.editorial`），目录与模块首页支持 YAML `author` 行尾淡色署名（`· 作者`）。
  - iPad / iPhone 补齐书刊化模块主页（`IOSModuleHomeView`，iPad 宽屏同步展示 `.acdian-stickers.json` 贴纸）、`全部 / 文件名 / 正文提到` 分组搜索、反向链接抽屉（`IOSBacklinksDrawer`）与 4 段过滤附件库；彻底删除已废弃的旧只读栈（`ReaderStore`、`PageDB`、`MarkdownScreen`）、侧栏添加卡片索引入口、单标签重复顶栏及只读模块越权菜单。
  - **端侧差异保留**：Mac 无侧栏极简桌面与双页卷页；iPhone EPUB 强制单页与底部单手悬浮 HUD + 亮度调节；iPad `Teaching/` 专属 `PencilKit` 极低延迟手写批注层（`.<文件名>.drawing` sidecar 持久化）。

## 下一步

- 真机验证 iPhone 与 iPad **1.9.1 Build 2** 的模块主页、搜索分组、EPUB 单页排版及 Teaching Apple Pencil 批注手感。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

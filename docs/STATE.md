# 状态

更新：2026-12-14

## 现在

Mac 和 iOS / iPadOS 版 **1.9.1**（跨端视觉功能对齐、批注公式/折叠/AI Prompt 增强、iPad Teaching 手写批注落地）。
- **批注与 AI 问答体验升级**：
  - 批注卡片加宽至 `324px`（侧轨 `356px`），全面支持行内 `$...$` / `\(...\)` 与块级 `$$...$$` / `\[...\]` **KaTeX 公式渲染**；每条提问、每条 AI 回答及整张批注卡片均可独立折叠/展开（`toggle`）并持久化折叠态。
  - 新增可自定义 **AI 问答 Prompt**（默认 80–150 字极简高密度结论先行，可在设置页及批注栏内嵌 `Prompt` 面板实时调整与一键恢复默认）；修复代码块刚打开页面时的横向滚动与光标跟随。
- **三端统一书刊视觉与端侧差异**：
  - 统一暖羊皮纸色板、`PaperSurface`、`Font.editorial` 与 YAML `author` 行尾淡色署名（`· 作者`）；iOS/iPad 补齐书刊模块主页（iPad 展示同步贴纸）、分组搜索与反向链接，彻底删除旧 `ReaderStore` 只读栈；保留 Mac 双页无侧栏、iPhone 单页底部 HUD + 亮度滑块、iPad `Teaching/` PencilKit `.drawing` sidecar 手写层。

## 下一步

- 按需推送包含代码块横滚修复与批注公式/折叠/AI Prompt 的 iOS **1.9.1 Build 3** 到 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

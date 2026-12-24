# 状态

更新：2026-12-24

## 现在

Mac 和 iOS / iPadOS 版 **1.9.9**（TestFlight 最新已上传 **1.9.9 Build 1**；最新翻页与续读优化已装入真机 `Hermes 🪽` 与本机 Mac）。
- **iOS 翻页零黑点与 120fps 跟手**：全局关闭 WebKit 点击灰黑高亮、去多列悬挂标点并规范列表缩进；`WKWebView`/宿主改不透明主题色；Metal 卷页改为 Display P3 + `presentsWithTransaction` 同步覆盖、透明像素按纸色合成、单页背面用纯纸色并抹平 `d=0` 折痕、拖页先用纸色底图再无缝切换目标页、取消拖页等 `panSettled` 双 rAF 再隐藏；`.slide` 接入 1:1 跟手拖动；`isColumnOccupied` 改为 O(1) 逆向扫描。
- **零摩擦续读与统一就绪幕布**：主页续读条首帧缓存零跳动、按书籍/笔记真实时间排序；修掉冷启动双重跳栈重载与导航栏闪烁；高亮与 `#hl=` 深链预嵌首帧并等字体落稳后再以主题配色幕布揭幕；本地文件直读与 `EPUBBook`/章节缓存免重算；PDF 接入 `BookStore` 续读页码恢复与明暗背景同步。
- **外部文章统一剪藏入口**：`scripts/clip.py` 已接入 `$PATH`（`acdian-clip`），升级为 DOM Readability 打分、表格/代码块语言、图片宽高去噪与跨 Agent skill 硬约束。

## 下一步

- 真机验收 iOS 翻页（卷页/滑动）无黑点、续读无跳动与开场幕布衔接；确认满意后按需发 1.9.10 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

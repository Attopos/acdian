# 状态

更新：2026-12-24

## 现在

Mac 和 iOS / iPadOS 版 **1.9.9**（TestFlight 最新已上传 **1.9.9 Build 1**；最新翻页、续读与中英文字体系统性修复已装入真机 `Hermes 🪽` 与本机 Mac）。
- **iOS 中英文字体系统性重构**：新增纯 Swift `TTCFaceExtractor` 从 `.ttc` 按 PostScript 名拆出独立常规/粗体 `.ttf` 并落盘缓存（根治宋体误加载 `Songti.ttc[0]` `Black 900` 过粗与缺字）；光学重校准宋体/明朝/楷体/圆体/黑体五套字重（楷体正文用 `STKaitiSC-Bold` + 粗体 `Black`，圆体正文用 `Light` + 粗体 `Regular`，明朝用 `STSongti-SC-Light` + `Charter`）；用 `unicode-range` 保护中文标点；关 `font-synthesis` 去伪粗伪斜、恢复代码等宽、OPF `<dc:language>` 锁全书语言、对齐设置预览 1:1；修复 Markdown 编辑器 18px 锁死、双重中英间距与 `Font.editorial` 衬线/无衬线混搭。
- **iOS 翻页零黑点与零摩擦续读**：不透明纸色 `WKWebView` + P3 同步提交 Metal 卷页 + `.slide` 120fps 跟手；主页首帧续读缓存、冷启动防重载、主题配色开场幕布与 PDF 续读页码恢复。
- **外部文章统一剪藏入口**：`acdian-clip`（`scripts/clip.py`）升级 Readability 打分、表格/代码块与图片去噪，配跨 Agent skill 硬约束。

## 下一步

- 真机验收 iOS 宋体/楷体/明朝/圆体/黑体与中英文混排、翻页与续读效果；确认满意后发 1.9.10 TestFlight。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

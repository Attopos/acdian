# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建并实测运行，iOS + 分享扩展全量编译通过）：
- **中英文出版级字体与单一强调色纪律**：内置注册 `Newsreader` 光学可变英文衬线（自动光学字号 + 真斜体）级联 `Noto Serif SC` / `STSongti-SC` 并搭配 `JetBrains Mono` 等宽眉标，统一首页与正文标题的衬线人格；正文列表圆点与引用竖线退回 `36%` 炭墨色，`Pitch / TL;DR` 改为上下细墨线杂志按语，标题日期药丸框改为页首无框印刷眉标 `▪ MODULE · DATE`。
- **全站手绘粗细变化单线炭笔图标（`ACCharcoalIcon`）**：新增 45 枚带笔压粗细起伏与手部微颤的 CoreGraphics 炭笔单线矢量（激活态带微偏位玫红套印墨点），全量替换双端侧栏、顶栏、查找栏、弹层、书库与空态中的苹果公版 `SF Symbols`。
- **单页零标签框滚动面包屑 + 杂志扉页总览**：Mac 只开单篇文档时不渲染浏览器式 Tab 框，滚过主标题后轻柔浮现 `模块 / 页面标题` 路径；点击 `ACdian` 进入杂志扉页（刊头日期 + 顶部 2 个主阵地近稿直达卡 + 下部无框双栏目录线）。

## 下一步

- 实际体验 Mac 版 `Newsreader` 混排手感、无框按语块、单页滚动面包屑与全站手绘炭笔图标；确认后发 TestFlight 在 iPhone / iPad 验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

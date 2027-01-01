# 状态

更新：2027-01-01

## 现在

Mac 与 iOS / iPadOS 版 `1.11.0`（本机 Mac 已通过 `--smoke-test` 预检安装并运行）：
- **书库（Library）进度持久化与跨端同步加固**：`reader.js` 锁定首开 `pinnedRestoreTarget` 直至用户真实翻页/滚动（阻断 `0×0` 初尺寸、异步字体加载与 `safeArea` 重排抓偏锚点并反写磁盘），补齐跨段落空白归一化 `quote` + 非空白首字矩形锚点解析、滚动模式完整语义锚点、Mac 端 `initialHighlights` 首帧预嵌及卷页/失焦即时 `flushMetrics`；`AppModel` 轮询与激活时直接比对 `.acdian-reading-progress.json` 戳记同步 iCloud 远端进度并实时跳页，iOS 加后台写保护，`<0.5%` 已读统一显示 `1%`，补齐双端 PDF（含分屏）与重启会话恢复。
- **Claude 单栏直观导航与出版级排版**：Mac `236pt` 单栏侧边栏与 iPad 侧栏统一快捷动作、「空间」与工具底栏，iPhone 补齐分组菜单与右侧滑出大纲；全链路注入 `Newsreader` 可变衬线与 46 枚 `ACCharcoalIcon`，全路径根治重复 `# H1` 标题。

## 下一步

- 若需将书库进度持久化修复同步推至 iPhone / iPad，升 `1.11.1`（重置 `CURRENT_PROJECT_VERSION` 为 `"1"`）发 TestFlight 并在真机验收跨端续读。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；`build.sh` 已内置 `--smoke-test` 预检拦截任何启动崩溃。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

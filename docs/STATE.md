# 状态

更新：2027-01-01

## 现在

Mac 与 iOS / iPadOS 版 `1.11.1`（Mac 已通过 `--smoke-test` 预检安装并运行，iOS + 分享扩展已发 TestFlight）：
- **Mac 端 EPUB 翻页与高亮划词零冲突**：将鼠标点击/拖拽卷页区严格收束至 `#ac-epub-frame` 外侧留白页边距，正文区 100% 归还划词与高亮；新增活跃选区/高亮浮层/刚收起选区防误翻保护（拦截 `mousedown`/`mousemove`、`wheel` 与键盘翻页），放行 `Shift+←/→` 键盘微调选区。
- **书库（Library）进度持久化与跨端同步加固**：首开钉死 `pinnedRestoreTarget` 阻断字体/尺寸重排漂移与反写磁盘，补齐跨段空白归一化就近锚点、滚动模式语义锚点、Mac 首帧预嵌高亮、`.acdian-reading-progress.json` 点文件实时同步跳页、iOS 后台写护航与 `<0.5%` 进位 `1%` 显示。

## 下一步

- 在 Mac 与 iPhone / iPad TestFlight `1.11.1 (1)` 真机验收跨端续读进度同步与 Mac 划词高亮手感。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；`build.sh` 已内置 `--smoke-test` 预检拦截任何启动崩溃。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

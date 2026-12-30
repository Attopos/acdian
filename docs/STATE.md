# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.11.0`（本机 Mac 已通过 `--smoke-test` 预检安装并运行，iOS + 分享扩展已发 TestFlight）：
- **Claude 单栏直观导航（零重复顶栏、无 Recents 干扰）**：Mac `236pt` 单栏侧边栏（`⌘\` 停靠或左缘浮卡预览，浮卡不重复顶栏 Logo/开关，兼容左分屏与 EPUB 窗口红黄绿避让）与 iPad 侧栏统一仅保留快捷动作、「空间」（按需展开一级分组）与工具底栏；iPhone 端补齐模块分组菜单、右侧滑入目录抽屉与精简导航栏。
- **出版级双语排版、全站手绘炭笔图标与单一主色纪律**：全链路（含双端 EPUB `WKWebView`）注入 `Newsreader` 可变衬线级联思源宋/华文宋（修复 iOS 宋体过粗合成），替换全端 46 枚 `ACCharcoalIcon`；收回列表与引用玫红，修正深色模式全部玫红主按钮白字对比度，全模块总览升级为杂志扉页。
- **全路径根治重复 `# H1` 标题与冗余计数**：支持跳过 YAML Frontmatter 及容忍括号日期/空格/【标签】前缀识别并剥离重复一级标题，新建草稿/双链/剪藏/Case Study 不再向正文写入重复 `# 标题`，盲盒与 JD 抽屉同步剥离 Frontmatter 与重复标题；全端清除回潮计数徽章。

## 下一步

- 在 iPhone / iPad TestFlight `1.11.0 (1)` 真机验收杂志扉页、分组切换菜单、右侧滑出大纲与 `Newsreader` 混排手感。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；`build.sh` 已内置 `--smoke-test` 预检拦截任何启动崩溃。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

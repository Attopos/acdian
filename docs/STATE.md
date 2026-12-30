# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **Claude 式单栏直观侧边栏（废除纯图标窄轨与臃肿二级文件树）**：全端统一为 `236pt` 单列导航（Mac 支持 `⌘\` 固定停靠与折叠后左缘悬停浮卡预览，iPad 同步单列常驻）：顶部直接提供「+ 新建页面 / 搜索 / 快捷剪藏」，中部「空间」以清晰图标+高对比模块名呈现（仅按需展开当前模块的一级分组，不塞多级目录与单篇文件），下部附带「最近」6 篇直达列表与「设置 / 盲盒 / 贴纸 / 垃圾桶」底栏。
- **纯净顶栏、精简右目录与横向项目目录卡**：Mac 右上角移除无文字说明的裸图标簇，阅读带标题文档时显示带文字的「目录」胶囊并联动 `216pt` 细线右侧大纲；全模块启动页升级为双列横向项目卡（`44×44` 剪纸徽章 + 模块名 + 最新笔记预览），题头保持单一无框模块印记与原序分组列表。

## 下一步

- 实际体验 Mac 版 `⌘\` 侧边栏停靠/浮卡切换、「空间 + 最近」单列跳转与精简右大纲手感；确认后发 TestFlight 在 iPhone / iPad 验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

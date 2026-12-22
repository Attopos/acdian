# 状态

更新：2026-12-22

## 现在

Mac 和 iOS / iPadOS 版 **1.9.7**（TestFlight 最新已上传 **1.9.7 Build 1**，待发 Build 2）。
- **iPhone 主页重做与 120fps 下拉搜索**：顶部单行续读条 + 两张等高 `82pt` 高频主卡（`wandering-wondering` / `书库`）+ 两列等高 `54pt` 无数量轻卡片分组；移除右上角重复搜索项，下拉搜索改用零每帧状态刷新的 120fps 橡皮筋跟手动画；主页 `presentModules` 持久化缓存实现 0ms 瞬开，启动等待页采用 ACdian 原版曲线字标连续手绘笔迹动画。
- **每日卡片与 EPUB 选区/高亮分离**：每日卡片复用 `EditorHost.preview` 正文 live-editor 渲染管线并拉高默认展示高度（`.fraction(0.75)`）；EPUB 拆开「划词选中（整行背景填充）」与「点击高亮（仅贴合文字背景 `.ac-hl-rect`）」两套状态并裁剪重叠高亮；iOS 修复 `UITapGestureRecognizer` 截断点击与选区期 `UIPanGestureRecognizer` 抢手势问题，点按已有高亮改用原生 `UIEditMenuInteraction` 弹出工具栏；EPUB 书摘平铺存入 `wandering-wondering/`。
- **Share Extension 与全链路稳定**：`ACdianShare` 黑粉品牌动效、微信 `.pic_hd` 归一化、纯图片静默入 `Attachments/`、iCloud 协调读与防覆写、书库与 EPUB/PDF 系统性排雷。

## 下一步

- 在 Mac 重新构建并上传 TestFlight 1.9.7 Build 2，在 iPhone / iPad 验收 EPUB 选区与高亮分离效果及新版主页。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

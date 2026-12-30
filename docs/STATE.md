# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **视觉语言整体切换到 Signal × Claude 暖调工作室**：去掉全端撕纸条、撕纸竖边、黑色粗双线、硬偏移黑影、切角框、折角、裁切十字、半调拼贴与逐行 `📄` 图标；`DesignTokens.swift` 里的旧原语在根部改成柔和实现，残留引用不会再画出朋克杂志效果。
- **配色**：浅色燕麦纸 `#F4EFE6` / 卡片 `#FAF7F1` / 墨 `#1F1D1A`；深色暖石炭 `#191816` / 卡片 `#23211E` / 墨 `#EDE7DC`；玫红降为矿物莓红 `#BE3B65` / `#E26D92`，新增 Signal 矿物靛蓝 `#354A73` 做选中胶囊与模块图腾。纸纹、LaunchBackground、6 套 WebView/EPUB CSS 同步。
- **布局**：无标签时顶栏无底色无分割线；模块首页去掉左侧浮动子标签栏，改成 ≤740pt 居中单栏（木刻图腾 + 标题 + 胶囊筛选 + 2–3 张带 TL;DR 摘录的精选卡 + 无线条排印列表）；左右抽屉贴边、细线、柔阴影。
- 6 枚木刻水粉图腾 `Resources/print/totem-*.png`（模板图，跟随主题着色）。

## 下一步

- 实际体验 Mac 新首页与抽屉；确认后发 TestFlight 在 iPhone / iPad 上验收。
- 旧 `torn-*` / `collage-*` 素材已无视觉作用，确认无回退需求后可删除并清理对应原语。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

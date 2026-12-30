# 状态

更新：2026-12-30

## 现在

Mac 与 iOS / iPadOS 版 `1.10.3`（本机 Mac 已安装最新构建，iOS + 分享扩展全量编译通过）：
- **玫红白 / 白玫红双极性色块剪纸与粗细炭笔美术体系**：严格收敛为“玫红白”与“白玫红”双极性（浅色暖纸白 `#FAF8F4` / 卡片 `#F3EFE9` / 暖炭墨 `#1B1718` / 莓玫红 `#C6496D`；深色暖炭 `#161415` / 卡片 `#211E20` / 暖乳白 `#F4EFEA` / 莓玫红 `#DF6A8C`），彻底清除靛蓝与杂色；纸纹、LaunchBackground、ShareExtension 与 6 套 WebView/EPUB CSS 全量对齐。
- **18 枚原创无描边剪纸 + 压感干炭笔图案引擎（`ACCutoutRenderer`）**：基于 CoreGraphics `SmoothField` 手工剪纸边与不均质粗细干炭笔触（`2x` Retina 缓存），绘制 18 枚原创母题与题头小书页徽记 `ACMastheadMotif`，随浅/深色自动切换双极性。
- **首页与启动页信息组织**：左对齐衬线题头 + 无框小徽记 + 内联胶囊搜索/粘贴链接直剪栏 + 高对比 `Color.ink` 筛选胶囊 + 三栏并排色块精选卡（Mac/iPad 三栏、iPhone 横滑）+ 右对齐 `Subtag · Author` 极细横线阅读目录；启动页同步为双极性色块模块卡网格。

## 下一步

- 实际体验 Mac 版双极性色块卡片与目录节奏；确认后发 TestFlight 在 iPhone / iPad 上验收。
- 确认无回退需求后，可清理早期未再引用的 `Resources/print/torn-*` 与 `collage-*` 旧贴图文件。

## 注意

- 改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`；浏览器集成测试 `node --test live-editor-integration-tests.cjs` 需 Playwright。
- 每次 TestFlight 升 `MARKETING_VERSION` 时，必须把 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（同步 `build.sh`）。

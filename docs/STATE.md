# 状态

更新：2026-12-11

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 2 已发 TestFlight）。
- 全部模块首页统一为单列合流书刊清单（2026-12-11，`Sources/WorkspaceView.swift`、`iOS/WorkspaceScreen.swift`、`Sources/ModuleViews.swift`）：无论是否配置 `.acdian` 工作台，所有模块首页统一采用 32pt New York 模块名 + 居中单列清单（左侧标题 + 右侧极淡目录/领域词 + 细线分隔）。
- 排版细节调优（2026-12-11，`Resources/live-editor.css`、`Resources/reader.css`）：大标题用苹果原生 `New York` + `PingFang SC`，正文与清单用 `SF Pro` + `PingFang SC` 且正文加粗柔和至 `500`；收紧连续图片间距至 ~26px。
- 英文单词自动补全（`→` 采纳）与拼写红线、侧栏精简、`⌘P` 统一搜索与居中、批注热重载与 `@AI名称` 轻量渲染、本地每日备份与每周日 21:00 Google Drive 备份自动化均已落地。

## 下一步

- 在 ACdian Mac 端核验各模块首页统一样式与排版细节；按需打 iOS TestFlight 包同步。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/live-editor.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

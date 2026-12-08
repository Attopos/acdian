# 状态

更新：2026-12-08

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 1）。
- Mac 侧栏与工作台极简重构（2026-12-04，`Sources/ContentView.swift`、`Sources/ModuleViews.swift`、`Sources/SidebarFacets.swift`、`Sources/WorkspaceView.swift`）：侧栏改为单行 `ModuleSwitcher` 弹层、筛选收进搜索框弹层并移除「修改时间」、中性文件夹图标（收起实心/展开空心）与行尾类型角标；工作台页改为下划线状态 Tab、按日期倒序的统一分组清单，以及左右并排的分组列表卡片（Arena 合并 Prysm 与 2033 科技进主列表，底部为「复盘与工具 / 简历与作品集」双栏）。
- 侧栏搜索与单标签页：全库搜索按「文件名 / 正文提到」分组，⌘F 本页查找、⇧⌘F 全库搜索、⌘O 跳转；打开/新建页默认替换当前标签页，删图 2 秒后同步移入垃圾桶且撤销可恢复。
- 模块首页与路线图：模块 `home` 指向 `.acdian` 组件时点进模块默认打开且隐藏于侧栏/搜索；`ComponentKind.workspace` 渲染 Arena 工作台，CS / Design 为常驻缓存路线图画布。
- 编辑器与渲染：中文旁强调放宽（`Resources/cjk-emphasis.js`）、评论高亮嵌在表格单元格内、编辑器光标与代码块边缘手感修复；代码块改为整块共享最大横向滚动宽度并保留右侧留白与底部滚动条，行号栏改为不透明底色避免滚动透字（`Resources/live-editor.js`、`Resources/live-editor.css`）。

## 下一步

- 页面里 18 处坏链接待用户决定怎么改；iPhone 新首页与 Workspace 组件的 iOS 适配待看真机。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright（`ACDIAN_PLAYWRIGHT`、`PLAYWRIGHT_BROWSERS_PATH`）；Swift 测试编译需带上 `Sources/Roadmap.swift`、`Sources/Workspace.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

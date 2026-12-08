# 状态

更新：2026-12-08

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 1）。
- Mac 侧栏为筛选式（`Sources/SidebarFacets.swift`）：筛选框 + 模块 / 类型 / 标签（标题【】） / 修改时间四组；模块标题行（`Sources/ContentView.swift`）已收口为单一「新建（+）」菜单（含新建页面 / 新建文件夹），有 `home` 的模块增加一键回到首页图标（`house` / `house.fill`）。
- 模块首页（`AppModel.moduleHomes`、`showModuleHome`）：`home` 指向 `.acdian` 组件时点进模块自动显示、不出现在侧栏/搜索/⌘O/标签页。
- 工作台组件（`Sources/Workspace.swift`、`Sources/WorkspaceView.swift`）：原生 SwiftUI 渲染状态分组的 Pipeline 卡片与底座资产网格，作为 Arena 模块首页（`Arena/Arena.acdian`）默认打开。
- 原生 JD 对照抽屉（2026-12-08，`Sources/JDReferenceDrawer.swift`、`Sources/ContentView.swift`）：当打开的 `.md` 所在目录或其上级存在 `JD.md` 时，编辑区右上角出现 `JD` 胶囊按钮，点击在右侧拉出常驻对照面板随时核对。
- 编辑器与渲染：中文旁强调放宽（`Resources/cjk-emphasis.js`）、评论高亮嵌在表格单元格内、页面编辑器光标/空行/代码块边缘手感修复。
- 知识路线图（CS / Design 首页）：结构图部件 + 手绘连线 + 内置品牌 logo / 节点自带 24×24 SVG 图形；支持随宽度缩放与详情面板全屏阅读。

## 下一步

- 页面里 18 处坏链接待用户决定怎么改；iPhone 新首页、Workspace 与 JD 对照抽屉的 iOS 适配待看真机。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright（`ACDIAN_PLAYWRIGHT`、`PLAYWRIGHT_BROWSERS_PATH`）；Swift 测试编译需带上 `Sources/Roadmap.swift`、`Sources/Workspace.swift`、`Sources/JDReferenceDrawer.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

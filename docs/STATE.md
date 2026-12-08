# 状态

更新：2026-12-08

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 1）。
- Mac 侧栏为筛选式（`Sources/SidebarFacets.swift`）：筛选框 + 模块 / 类型 / 标签；模块标题行（`Sources/ContentView.swift`）已收口为单一「新建（+）」菜单，带 `home` 的模块增加一键回到首页图标（`house` / `house.fill`）。
- 模块首页（`AppModel.moduleHomes`、`showModuleHome`）：`home` 指向 `.acdian` 组件时点进模块自动显示、不出现在侧栏/搜索/⌘O/标签页。
- 工作台组件（`Sources/Workspace.swift`、`Sources/WorkspaceView.swift`）：原生 SwiftUI 渲染状态分组的 Pipeline 卡片与底座资产网格，作为 Arena 模块首页默认打开。
- 原生 JD 对照抽屉（`Sources/JDReferenceDrawer.swift`）：当 `.md` 同级或父级存在 `JD.md` 时，编辑区右上角出现 `JD` 按钮拉出对照面板（支持标题、无序/有序列表、复选框与引用悬挂排版，并与页内查找框/评论折叠入口互不遮挡）。
- 编辑器与排版（2026-12-08）：表格行列把手改为跨边框紧凑胶囊、移至相邻块立即收起且加行条不再压住下方分割线，补齐表格底角圆角并消去重复右边框；提示块与引用内列表渲染圆点/编号及可勾选复选框；YAML Frontmatter 解析为元数据卡片而不再误判为分割线加二级标题；中文整词装饰避让评论与高亮区间。
- 知识路线图（CS / Design 首页）：结构图部件 + 手绘连线 + 内置品牌 logo / 节点 24×24 SVG 图形；支持随宽度缩放与详情面板全屏阅读。

## 下一步

- 页面里 18 处坏链接待用户决定怎么改；iPhone 新首页、Workspace 与 JD 对照抽屉的 iOS 适配待看真机。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright（`ACDIAN_PLAYWRIGHT`、`PLAYWRIGHT_BROWSERS_PATH`）；Swift 测试编译需带上 `Sources/Roadmap.swift`、`Sources/Workspace.swift`、`Sources/JDReferenceDrawer.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

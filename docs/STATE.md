# 状态

更新：2026-12-03

## 现在

Mac 和 iOS 版 1.7.3（iOS 构建号 1）。
- Mac 侧栏搜索与筛选（`Sources/SidebarFacets.swift`、`Sources/ContentView.swift`）：侧栏输入框改为全库跨文件夹搜索，纵向依次列出「文件名」匹配（带路径）和「正文提到」（带关键词高亮片段，点击直达对应位置）；⌘F 本页查找，⇧⌘F 全库搜索，⌘O 跳转到页面（`Sources/QuickJump.swift`）。
- 单标签页替换与图片同步进垃圾桶（2026-12-03）：打开/新建页默认替换当前标签页，启动仅恢复活动页；删除文档中任何非只读目录下的图片（含 `![[]]`、`![]()`、`<img src>`）若全库与分屏均不再引用，2 秒后自动移入垃圾桶，撤销或重新引用时自动恢复。
- 模块首页（`AppModel.moduleHomes`、`showModuleHome`）：模块 `home` 指向 `.acdian` 组件时点进模块自动显示、不出现在侧栏/搜索/⌘O/标签页；CS 和 Design 首页为常驻缓存的路线图网页视图。
- 工作台组件（2026-12-02）：新增 `ComponentKind.workspace`（`Sources/Workspace.swift`、`Sources/WorkspaceView.swift`），以原生 SwiftUI 渲染状态分组的 Pipeline 卡片与底座资产网格，作为 Arena 模块首页（`Arena/Arena.acdian`）默认打开。
- 编辑器与渲染：中文旁强调放宽（`Resources/cjk-emphasis.js`）、评论高亮嵌在表格单元格内、页面编辑器光标/空行/代码块边缘手感修复。
- 知识路线图（CS / Design 首页）：结构图部件 + 手绘连线 + 内置品牌 logo / 节点自带 24×24 SVG 图形；支持随宽度缩放与详情面板全屏阅读。

## 下一步

- 页面里 18 处坏链接待用户决定怎么改；iPhone 新首页与 Workspace 组件的 iOS 适配待看真机。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright（`ACDIAN_PLAYWRIGHT`、`PLAYWRIGHT_BROWSERS_PATH`）；Swift 测试编译需带上 `Sources/Roadmap.swift`、`Sources/Workspace.swift`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

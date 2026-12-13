# 状态

更新：2026-12-13

## 现在

Mac 和 iOS 版 **1.8.0**（Mind Palace 架构升级版，iOS Build 5 已发 TestFlight）。
- 全局代码逻辑、边界条件与性能系统性优化（2026-12-13，`Sources/`、`Resources/`）：
  - 核心与状态：修正模块/目录迁移时 `.acdian` 工作台文件与 `home`/贴纸映射、路线图保存 `NSFileCoordinator` 嵌套死锁、快照与自动保存竞态、只读保护、草稿批注/双链重写及分屏状态闭环；`stripFrontmatter` 零分配切片、CommonMark 代码围栏状态机、括号文件名附件识别、父目录符号链接越界校验与锁保护有界缓存。
  - 搜索与索引：`linkFacts` 复用后台预解析边集（O(Edges)）、当前页打字不再触发反向链接全库扫描、双链重写优先读内存缓存、删除同步清理搜索索引。
  - Mac 界面与桥接：主/分屏编辑器用轻量 `configKey` 消除首开双发 IPC 与每次按键 JSON 序列化、补齐分屏快捷键/粘贴/保存/外部合并刷新、`JDReferenceDrawer` 防抖协调落盘、`PaletteKeyHandler` 失活解绑、`OutlineHost` 去嵌套与序号定位、贴纸反色与组件派生数据缓存。
  - 实时编辑器 JS：表格与语法树局部按需解析、位置无关 Widget DOM 复用、代码块三阶段无重排测宽、跨端 IME 组合态保护、行内 HTML 标签原子化、页内重命名保留撤销栈、批注局部重锚定与文首/文末块逃逸。

## 下一步

- 在 ACdian Mac 端实际体验长文编辑、分屏联动、目录改名与全局快捷键，确认各项交互顺滑。

## 注意

- 编辑器浏览器测试 `node --test live-editor-integration-tests.cjs` 要 Playwright；改 `Resources/*.js` 后须先执行 `node build-editor.mjs` 再 `./install.sh`。
- 旧版本 App 改模块设置会写掉 `home`；旧版本保存路线图会写掉 `flows`、`topic`、`glyph`、`diagram`。

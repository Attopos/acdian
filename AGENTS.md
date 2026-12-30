# ACdian

黑粉配色的本地 Markdown 阅读器与实时编辑器，Mac 版加 iOS / iPadOS 版。资料库在 iCloud，每个 `.md` 是一页，顶层文件夹是模块。

开工前先读 `docs/STATE.md`（做到哪、下一步）；需要背景时读 `docs/DECISIONS.md`。功能和验证记录见 `README.md`、`TESTING.md`。

## 位置

- 源码就是本仓库（GitHub `Attopos/acdian`，分支 `main`），位于 `~/Developer/acdian/Project/work/acdian`。
- App 实际使用的资料库在 iCloud：`~/Library/Mobile Documents/iCloud~com~acdian~reader/Documents`。`~/Developer/acdian/Backup/` 是它的同步备份（`scripts/backup-sync.py` 同步，旧文件暂存在 `Backup-deleted/`），不要在那里改内容。
- 资料库的写作规范见资料库根目录的 `AGENTS.md`。
- 项目规则只有本文件这一份。`~/Developer/acdian` 等外层目录不放 `CLAUDE.md` 或其他规则文件；从外层目录开工时，规则读这里：`~/Developer/acdian/Project/work/acdian/AGENTS.md`。

## 开发

- 改完代码直接 build 并 push，不用先问。Mac 版用 `install.sh` 构建并安装到 `/Applications/ACdian.app`（`build.sh` 已内置 `--smoke-test` 预检：初始化多语言字典、注册字体并渲染全部手绘/剪纸图元，任何启动级崩溃都会在替换 `/Applications/ACdian.app` 之前拦截；代码里严禁对 `hashValue` 做有符号算术乘法，统一用有界稳定种子，向 `Localization.swift` 加词条前必须确认无重复键）。
- 每次升级版本号（`MARKETING_VERSION`）发 TestFlight 时，必须同时将 `project.yml` 的 `CURRENT_PROJECT_VERSION` 重置为 `"1"`（并同步 `build.sh` 的 `CFBundleShortVersionString`），禁止沿用上一版本的 build 号。
- 不用模拟器，直接装真机测试；每次 build 或测试后立即关闭模拟器、删除构建中间文件。
- commit 和 PR 里不加 Co-Authored-By、Claude-Session 等署名行。
- 代码里不写注释（2026-11-29 已全部删除；第三方库和构建产物 `Resources/vendor/` 除外）。

## 资料库

- 文件夹名一律用英文（项目目录和资料库里都是）；文件名（页面标题）可以用中文。
- 目录即标签（无侧栏平铺模型）：顶层模块目录作为一级 Tag，模块内最多保留一层子目录作为 Subtag（如 `CS/Networking`），无明确 Subtag 的文章直接挂在模块主目录下；避免深层嵌套文件夹，不再在正文维护 `#tag`。
- 新建文件或目录时，**禁止在名称前加序号前缀**（如 `00 - `、`01 - `、`1. ` 等），直接采用语义化名称；排序交由 `.acdian-order.json` 或目录结构本身处理。
- 写入 Markdown 页面时，**禁止在正文开头写与文件名重复的 `# 一级标题`**（ACdian 顶部已自动渲染文件名作为 `cm-page-title` 大标题；正文直接从导语或 `## ` 小节开始）。
- 模块首页标题（module 名称）下方不显示任何介绍/副标题行（Mac `WorkspaceView` 与 iOS `WorkspaceScreen` 均不渲染 `doc.subtitle`，`.acdian` 首页文件也无需填写介绍文案）。
- 批注回复（`.<文件名>.md.comments.json`）：AI 回答用户阅读批注时，直接向对应 thread 的 `replies` 追加回复，回复开头必须标注 `@AI名称`（如 `@gemini`、`@claude`、`@codex`），以便区分用户提问与 AI 回答。
- 抓取外部网页/公众号文章存入 ACdian 时，**必须统一调用 `acdian-clip`（即 `~/Developer/acdian/Project/work/acdian/scripts/clip.py`）**，禁止手写临时抓取脚本、手动拼 Markdown 或只保存纯文字；脚本会自动将封面与正文图片下载至 `Attachments/` 并以 `![[文件名]]` 嵌入、去重封面且不写重复 `# ` 一级标题。若目标页需前端渲染或登录，先取得页面 HTML 后通过 `acdian-clip --html-file <path> <url>` 走同一管线；若有原版 PDF 需求则优先核实官方原版 PDF。
- 当用户要求回答某篇 ACdian 文档里的批注（Comments）问题时，直接将精炼通俗的解答追加写入该文档对应的 `.<文件名>.comments.json` 中对应 thread 的 `replies` 数组里，避免只停留在聊天记录中。
- 新增模块：在资料库根目录建文件夹，并在 `.acdian-modules.json` 和 `.acdian-order.json` 里登记。
- 内置组件（`.acdian`）：支持 `Card Index`（卡片索引）、`Knowledge Roadmap`（知识路线图）、`Workspace`（工作台）三类内置视图，由 Agent 按需直接创建/维护对应 `.acdian` 文件，不在侧栏和命令面板暴露组件市场入口。
- 模块可以设 `"readOnly": true`：页面能打开，不能编辑、新建、删除或移入。Atlas 模块就是这样，内容由 `~/Developer/atlas-ac/tools/atlas.py sync` 写入。
- Teaching 模块：用户提问时，用直观、信息量充足的交互动画（`acdian-interactive`）回答。
- Antifragile 模块：记录抗风险的网络和金融基础设施，框架见 `Antifragile/总纲.md`。不写密码、恢复码、卡号、助记词等秘密，只写存放位置。

## 文档同步

- 每次修改在同一个提交里更新 `docs/STATE.md`；做了取舍就在 `docs/DECISIONS.md` 末尾追加一条。纯格式化、依赖升级等可在提交说明里写 `[skip-state]`。
- `docs/STATE.md` 每次整份重写，不往后追加：只写现在、下一步、注意三节，保持在 25 行以内（超出时 commit-msg hook 会提醒）。做完的细节写进提交说明，取舍写进 `docs/DECISIONS.md`（只追加，每条不超过四行）。测试记录这类越积越多的文件只留最近几个版本，更早的移到 `docs/archive/`。
- 这三份文档会自动同步到 Atlas（`~/Developer/atlas-ac`，github.com/Attopos/atlas-ac）和 ACdian 的 Atlas 模块，那边只读，只在这里改。
- 出了错或被纠正，把教训补进本文件的规则。

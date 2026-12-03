# 经验

[中文](#中文) | [English](#english)

## 中文

### 让 AI 少走弯路，让成果不必重来

模型又在重复上次的错误？刚跑通的代码，换个项目又要从头写？开启新对话，还得重新解释项目结构和开发约定？

**正确的路径留下，失败的原因记清。让这一次的尝试，成为下一次的经验。**

Jingyan（经验）是一套本地经验管理工具：通过 **Jingyan Skill**，让智能体在技术任务开始前自动查找并复用已有经验，并在你明确要求时，把经过验证的方案、可复用代码和失败原因整理成经验；通过 **经验 App**，像管理笔记一样浏览、搜索和整理它们。

- **做成的，留下来。** 保存有效步骤、关键代码和适用条件，减少重复探索。
- **走不通的，记清楚。** 不只记录“失败了”，还记录为什么失败、有什么证据、哪些条件下应该跳过这条路。
- **能复用的，带得走。** 项目经验保存项目专属约定，全局经验保存跨项目方法；完整资源包可以通过 ZIP 在电脑之间转移。

经验是供智能体检索的本地资料，不是模型训练或“永不犯错”的保证。复用前仍需核对版本、环境和适用条件；只有你明确要求总结时才创建经验，更新已有经验也需要明确指定并授权。

### 安装后，自动先查经验再做事

将「经验」Skill 安装到 Codex 并启用后，直接照常提出任务即可，**不需要每次加上“使用经验”或“先查经验”**。按照 Skill 的触发规则，Codex 会在编写代码、排错、安装、配置、设计、代码审查等技术任务开始前，自动检索与当前任务相关的本地经验和 Skill。

- **自动检索与复用。** 先查全局正确经验，再结合当前项目经验；项目里的具体约定优先。找不到适用的正确经验时，才查失败经验，用来排除适用的失败路线。没有相关资料就正常处理任务。
- **总结和更新需要你明确要求。** 完成任务、解决问题或遇到失败，都不代表允许自动保存经验。只有你要求“总结成经验”时才创建；更新则需要明确指定已有经验并授权。
- **效果不满意时先确认。** 已采用正确经验但结果不满意时，先询问你是否尝试其他方法；确认后再分析失败经验，避免重复走不合适的路线。

这里的“自动”是 Codex 根据任务与 Skill 描述进行匹配后执行指令，不是后台服务或每条消息前必定运行的强制 Hook；普通闲聊不属于默认触发范围。若没有触发，请检查 Skill 是否已启用并被加载，也可以显式指定 `jingyan`。参见 [OpenAI 的 Skill 调用说明](https://learn.chatgpt.com/docs/build-skills#how-chatgpt-and-codex-use-skills)。

### 全局经验和项目经验有什么区别？

两者的区别是**适用范围和保存位置**，不是经验的好坏；正确方案和失败经验都可以按范围保存。

| | 全局经验 | 项目经验 |
|---|---|---|
| 适用范围 | 跨项目复用的个人经验 | 当前项目专属的知识与约束 |
| 适合记录 | 通用代码、排错方法、构建流程，以及特定环境下的失败原因 | 目录结构、模块职责、业务规则、开发约定，以及项目特有的失败原因 |
| 保存位置 | 用户目录下的 `~/.jingyan/`（Windows 为 `%USERPROFILE%\.jingyan\`） | 当前项目下的 `docs/jingyan/` |
| 典型例子 | “SwiftUI 三栏窗口的实现方法” | “这个项目的三栏分别由哪些模块负责” |

简单判断：**换个项目仍然适用的，存全局；依赖当前项目背景的，存项目。**“全局”指本机当前用户的跨项目经验库，不代表公开发布，也不会自动云同步。

做任务时，先查适用的全局正确经验，再结合当前项目经验；项目里的具体约定优先于全局通用约定。不会为了当前任务去搜索其他项目的经验。保存时请明确说“总结成全局经验”或“总结成项目经验”；没有指定范围时，智能体会先询问。

### 需要总结或更新时，你可以这样说

日常任务会按上述规则自动检索；下面的提示词用于主动保存、更新或整理资源，不是每次执行任务前必须输入的命令。

**记住当前项目，保存为项目经验：**

```text
将当前项目的目录结构、模块职责和关键开发约定总结成项目经验。
```

**留下可跨项目复用的方法，保存为全局经验：**

```text
将本次已验证的通用解决方法总结成全局经验，保留适用条件，去掉项目专属信息与敏感内容。
```

还可以按场景使用下面的提示词。带书名号的名称是示例，请替换为实际经验名称。

| 你想做什么 | 可以这样说 |
|---|---|
| 留下成功方案和代码 | 将本次已验证的实现方案总结成全局经验，保留可复用代码、依赖版本和适用条件，去掉项目专属信息与敏感内容。 |
| 总结这一轮失败 | 总结这一轮的失败经验，保存为项目经验。记录实际尝试、失败原因和证据；原因拿不准时标明不确定性，让我判断。 |
| 更新指定经验 | 更新《项目结构与开发约定》这条项目经验，补充本次已经验证的变化，保留仍然有效的内容。 |
| 整理成可执行的 Skill | 将《发布检查流程》这条经验整理为全局 Skill，保留原经验，先不要安装到其他智能体。 |

### 用经验 App 管理资源

Skill 负责在对话中查找和整理经验，App 负责让这些资料看得见、找得到、带得走。

![经验 App 的三栏资源管理界面，使用独立示例数据](docs/images/jingyan-app.png)

*实际应用界面，截图使用独立示例数据，不包含个人经验库。*

1. **按类型和位置浏览。** 左侧筛选正确经验、失败经验或 Skill，也可以切换全局库和已登记的项目库。
2. **像读笔记一样查阅。** 中间列表按时间从新到旧排列，可搜索标题和正文；右侧显示渲染后的 Markdown、语法高亮代码，以及失败经验的原因和置信度。
3. **一次选中多个资源。** 单击单选，⌘ 单击增减选择，Shift 单击选择连续范围；也可以使用顶部的批量选择入口。
4. **通过 ZIP 迁移和分享。** 点击“导入”选择资源 ZIP；选中资源后点击“导出”或使用右键菜单，默认文件名为 `jingyan.zip`。单个资源对应一个文件夹，多个资源对应多个同级文件夹，附件一起保留。同名资源导入时会先询问是否替换。
5. **删除可以找回。** 右键选择移到废纸篓，确认后将整个资源包移入 macOS 系统废纸篓，而不是直接永久删除。
6. **在设置中调整偏好。** 左下角“设置”可切换界面语言，也可以在“安装配置”中管理智能体的 Skill 安装。

App 不直接编辑正文，也不会自动改写经验。需要修改时，在智能体中明确指定要更新的经验；修改完成后回到 App 刷新即可。分享资源前，请检查正文和附件中是否包含密钥、个人路径或项目私有信息。

### Skill 结构

本仓库根目录就是 Skill 源码，不包含 Plugin 或市场封装：

```text
jingyan/
├── SKILL.md
├── CAPTURE.md
├── INSTALL.md
├── agents/openai.yaml
└── scripts/jingyan.py
```

安装后，Jingyan 在兼容的 Agent 中只会显示为 Skill。对于 Codex，它会出现在 **Skills** 标签页，而不是 **Plugins** 标签页。

### 功能

- 先搜索正确经验：先查个人库 `~/.jingyan/.library` 和待迁移的旧全局资源，再叠加 `<project>/docs/jingyan/` 的项目约束。日常检索不联网。
- 找不到正确经验时才搜索 `kind: failure`，只用它排除已验证的失败路线，绝不照着执行。
- 正确路线效果不满意时先由用户确认是否换方法；确认后再分析失败经验，并把当前被否定路线加入跳过清单。
- 失败经验必须记录为什么失败及证据；原因拿不准时标明置信度并让用户判断。用户可以说“总结本次失败经验”或“总结这一轮失败经验”发起捕获。
- 从不搜索 `~/.jingyan/.projects.json` 中记录的其他项目。
- 通过 `JINGYAN.md` 识别经验包，通过 `SKILL.md` 识别 Skill 包。
- 优先应用项目级编码约定，再应用全局约定。
- 更新已有经验内容前必须获得明确授权。
- 创建或提升资源前会比较相似资料。
- 将经验提升为同级 Skill 包。
- 通过确定性哈希、原子移动、可恢复备份和 `~/.jingyan/.installations.json` 记录安全安装 Skill。

### 经验记录语言

新的经验记录默认使用英文。第一次进行普通记录时，Jingyan 会询问使用哪种语言，并将选择保存到 `~/.jingyan/.config.json`；安装过程本身不会创建此配置。该偏好设置在所有兼容的 Agent 之间全局生效。

使用已发布的运行时查看、更改或重置语言：

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py config show
python3 ~/.jingyan/jingyan/scripts/jingyan.py config set-language zh-CN
python3 ~/.jingyan/jingyan/scripts/jingyan.py config set-language en
python3 ~/.jingyan/jingyan/scripts/jingyan.py config reset-language
```

“这一次用中文记录”之类的明确要求只会覆盖当前一次记录，不会更改偏好设置。更新已有经验时会保留该文档的语言，除非用户明确要求并授权翻译。

### 推荐的 macOS 安装方式

对于新的 macOS 用户，推荐使用原生 **Jingyan** 应用。应用将安装引导和经验管理合并在一起，并且自包含：安装时不需要 Python、Git、网络连接、管理员密码、Plugin 或市场注册。系统要求为 macOS 13 或更高版本。

1. 在本仓库页面打开 **Releases**，选择最新稳定版本，展开 **Assets**，下载 `Jingyan-<版本号>-macOS-universal.dmg`（当前为 `Jingyan-0.2.0-macOS-universal.dmg`）。这是通用版，同时支持 Apple Silicon（`arm64`）和 Intel（`x86_64`）Mac。如果发布说明提供了 SHA-256 校验值，请进行比对。
2. 打开 DMG，将 **Jingyan** 拖入 **Applications**。
3. 打开 **Jingyan**。如果尚未为任何 Agent 安装，应用会显示安装引导。保留 **Codex** 选中；检测到的 Claude Code、WorkBuddy 和 CodeBuddy 安装也会被预选，可按需更改。
4. 检查路径和状态，然后点击 **Install** 或 **Update**。该操作仅授权安装器处理列出的目标。替换前，发生变化的副本会被移动到带时间戳的备份目录。
5. 安装任一 Agent 后，应用会进入经验管理界面；之后可在左侧面板底部的“设置 → 安装配置”中管理安装。请在目标 Agent 中开始一个新任务。在 Codex 中，Jingyan 始终显示在 **Skills** 下，而不是 **Plugins** 下。

应用始终先将仅包含运行时文件的 Skill 发布到 `~/.jingyan/jingyan`，再将完全相同的副本安装到所选的用户级 Agent 目录。它不会创建记录语言配置；Jingyan 会在第一次普通记录时询问，并默认使用英文。

管理界面直接读取文件系统，以三栏方式显示个人库、仍可读的旧全局资源和 `.projects.json` 中已登记项目的经验与 Skill。左侧的“正确经验 / 失败经验 / Skill”分类由应用根据清单文件自动推导，不会写回资源；打开失败经验时会明确提示它只用于排除路线，并要求核对适用条件、失败原因和置信度。“设置”固定在侧栏底部，包含“通用”“安装配置”“资源库”和“应用更新”。通用设置可以在跟随系统、简体中文和 English 之间切换界面语言，切换立即生效并持久化，但不会修改 Agent 的经验记录语言。所有正文都以只读 Markdown 渲染，围栏代码块会根据语言标记进行语法高亮；资源按 `updated_at`、`created_at`、文件修改时间依次回退后从新到旧排列。

App 和 CLI 共用一个个人 Git 经验库 `~/.jingyan/.library`，直接使用该库的 `origin` 和现有 Git/SSH 认证。资源库设置可分别控制启动检查、自动更新和自动上传；远程地址变化会撤销原同意。查看别人的经验时输入 Git URL，可先预览再选择导入完整资源包，浏览缓存不会进入日常搜索，也不会把导入的 Skill 部署给智能体。App 内置双架构 Python；单独用 CLI 需要 Python 3.9+，资源库操作需要 Git。命令、权限和旧库迁移见 [资源库说明](references/repositories.md)。

“应用更新”默认启用自动检查，每次启动最多检查一次且间隔至少 24 小时，通过公开 GitHub API 查询最新稳定发布；菜单“检查更新…”可以手动检查。发现更新只在侧栏“设置”显示提示，不会跳转或自动下载。网络、限流或无匹配文件会显示错误，不会误报为最新。仅选择版本号完全匹配的通用版 DMG；点击“下载 DMG”后写入“下载”目录，不覆盖已有文件，支持进度与取消。应用校验声明的大小和 GitHub 提供的 SHA-256 摘要（若缺失会明确提示），只允许受信任的 HTTPS 下载与重定向，保留 Gatekeeper 隔离属性。校验成功后可点击“打开已下载的 DMG”，手动拖入应用程序。不会自动替换或重启应用、更新 Skill 副本或同步资源库；HTTPS 和可用摘要不等于 Apple 公证或作者身份验证。

导入入口始终选择一个 ZIP 文件，ZIP 根目录必须包含一个或多个完整的经验包或 Skill 包文件夹。同名资源会集中弹窗确认，只有选择“替换”才会替换整个包及附件；取消不修改原内容，替换失败会尝试恢复原包。确认后若文件发生变化，会重新提示。弹窗支持简体中文、英文及跟随系统语言。

中间列表支持单击单选、⌘ 单击增减选择、Shift 单击连续选择，以及右键导出或移到废纸篓。右键已选项会操作整组选中资源，右键未选项则只操作该项。点击列表空白处会取消选择，刷新或搜索不会自动恢复已取消的选择；原有批量选择模式仍可使用。移到废纸篓前会显示中英文确认弹窗，取消不会移动任何文件。

导出始终生成一个 ZIP 文件：单个资源会解压为一个资源包文件夹；多个资源会解压为多个同级资源包文件夹。导出不会覆盖已有同名 ZIP。删除会把整个包及附件移动到 macOS 系统废纸篓。内容修改和新经验记录仍由 Agent 的 capture 流程完成。

本项目提供的 DMG 使用临时签名（ad-hoc），不包含个人 Developer ID 证书，未经 Apple 公证。首次打开下载的应用时，macOS 可能提示无法验证开发者。请先检查源码或从可信发布源获取产物；如果你明确选择信任该构建，可在尝试打开后前往 **系统设置 → 隐私与安全性 → 仍要打开**。也可以按照下方开发说明自行构建。临时签名不代表 Apple 已审核或公证该应用，不要全局禁用 Gatekeeper。

首个版本没有卸载或恢复按钮。结果页面和 `~/.jingyan/.installations.json` 会报告安装路径和备份路径；请保留较新的工作内容，并且只在确定哪个副本是权威版本后手动恢复备份。

### 高级用法：在终端安装当前检出内容

终端备用流程会先将仅包含运行时文件的 Skill 发布到扁平的个人库，再从该已发布来源安装到 Agent：

```bash
python3 scripts/jingyan.py deploy . \
  --agent custom \
  --target-root ~/.jingyan \
  --library-root ~/.jingyan

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan \
  --agent codex \
  --scope user \
  --library-root ~/.jingyan
```

如果新安装的 Skill 没有立即出现，请启动一个新的 Codex 任务。Codex 的用户级安装路径是 `~/.agents/skills/jingyan`，并显示在 **Skills** 下。

`--scope user` 让当前操作系统用户可在所有项目中使用该 Skill。`--scope project` 将其限制在单个项目中；如果当前目录不是该项目，请传入 `--project-root`。

### 从开源仓库安装

克隆仓库并运行上述命令。Codex 也可以使用内置的 `$skill-installer`：让它以 `jingyan` 为名称安装仓库路径 `.`。Skill 是包含 `SKILL.md` 的目录；Agent Skills 格式不要求使用 `.skill` 归档。

根目录安装器会从部署副本中排除 `README.md`、`docs/`、`tests/`、`tools/` 和 Git 元数据等仅供仓库使用的文件；`LICENSE` 随运行时一起保留。

### 其他兼容的 Agent

从已发布的 `~/.jingyan/jingyan` 源进行安装：

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent claude-code --scope user

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent workbuddy --scope user

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent codebuddy --scope user
```

目标根目录如下：

| Agent | 用户级范围 | 项目级范围 |
|---|---|---|
| Codex | `~/.agents/skills/` | `<project>/.agents/skills/` |
| Claude Code | `~/.claude/skills/` | `<project>/.claude/skills/` |
| WorkBuddy | `~/.workbuddy/skills/` | `<project>/.agents/skills/` |
| CodeBuddy | `~/.codebuddy/skills/` | `<project>/.codebuddy/skills/` |

对于其他兼容 Agent Skills 的宿主：

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan \
  --agent custom \
  --target-root /absolute/path/to/skills
```

### 安全更新

安装器拒绝覆盖内容不同的目标。请先检查来源、目标和报告的冲突。只有在明确授权更新时才使用 `--force`；安装器会将原目标移动到带时间戳的备份目录，并报告其路径。

### 开发

CLI 需要 Python 3.9 或更高版本，仅依赖标准库。构建原生应用需要包含 macOS 26 SDK 的 Xcode 26 或更新工具链，因为源码使用了 Liquid Glass API；最低运行系统仍为 macOS 13。

在 Mac 上构建原生 macOS 应用和 DMG：

```bash
bash installer/macos/scripts/build-app.sh
bash installer/macos/scripts/build-dmg.sh
```

产物为 `dist/Jingyan.app` 和 `dist/Jingyan-0.2.0-macOS-universal.dmg`。DMG 文件名从应用的当前版本读取，不会自行升版。应用包含 `arm64` 和 `x86_64` 两种架构，打包 DMG 前会校验两者均存在。脚本先移除主程序调试符号中的本机构建路径，再逐一临时签名内嵌 Mach-O，最后签名外层 App。不读取 `SIGNING_IDENTITY`，不使用开发者证书，也不执行公证或上传。外层签名命令为：

```bash
codesign --force --sign - --timestamp=none "dist/Jingyan.app"
```

`--timestamp=none` 明确禁用签名时间戳服务。打包检查会验证临时签名有效，且没有 Team ID 或开发者证书链。

执行离线检查（在 macOS 上还包括 Swift 测试和本地化校验）：

```bash
bash tools/check.sh
```

构建后执行 `bash installer/macos/Tests/Packaging/test_app_bundle.sh` 验证应用包，使用 `shasum -a 256 dist/Jingyan-0.2.0-macOS-universal.dmg` 生成校验值。测试中的安装操作使用临时目录；更新测试使用模拟网络，不下载真实发布。

贡献方式见 [CONTRIBUTING.md](CONTRIBUTING.md)，安全问题报告见 [SECURITY.md](SECURITY.md)。

### 安全性

安装前请检查每个 Skill 的清单、脚本、命令、网络行为和写入影响。安装或提升 Skill 不代表授权覆盖内容不同的已安装副本。Jingyan Skill 本身不会向智能体添加 Plugin、MCP 服务器、托管服务、身份验证流程或 Hook；macOS 管理界面直接操作本机文件，配置的远程资源库操作与应用更新功能会访问网络。

### 许可证

MIT

## English

### Less repeated trial and error. More reusable work.

Is your AI repeating the same mistakes? Rebuilding code you already got working? Asking you to explain
your project structure and conventions again in every new conversation?

**Keep what worked. Understand what failed. Give the next task a better starting point.**

Jingyan is a local toolkit for reusable knowledge. The **Jingyan Skill** tells your agent to automatically
find and reuse relevant knowledge before technical tasks, and to capture verified solutions, reusable
code, and failure reasons only when you explicitly ask. The **Jingyan app** lets you browse, search,
and organize those packages like notes.

- **Keep successful work.** Preserve effective steps, key code, and the conditions where they apply.
- **Explain failed approaches.** Record not just what failed, but why, the supporting evidence, and
  the conditions under which that route should be skipped.
- **Take useful knowledge with you.** Keep project-specific conventions in project packages and
  reusable methods in your global library. Transfer complete packages between computers as ZIP files.

These are local references for your agent, not model training or a guarantee against future mistakes.
Check versions, environments, and applicability before reuse. New entries require an explicit request
to capture the work; updating an existing entry also requires identifying it and authorizing the change.

### After installation: automatic lookup before technical work

Once the Jingyan Skill is installed and enabled in Codex, ask for work as usual. **You do not need to
add "use Jingyan" or "search my knowledge first" to every request.** Its trigger rules tell Codex to
automatically look for relevant local Jingyan entries and Skills before coding, troubleshooting,
installation, configuration, design, and code review.

- **Automatic lookup and reuse.** Search proven global entries first, then apply the current project's
  guidance; specific project conventions take precedence. Only when no applicable proven entry matches,
  consult failed entries to exclude applicable failed routes. Continue normally if nothing relevant exists.
- **Capture and updates require your explicit request.** Finishing work, fixing a problem, or encountering
  a failure does not authorize saving knowledge. Creating an entry requires a request to capture the work;
  updating one requires identifying the existing entry and authorizing the change.
- **Confirm before changing an unsatisfactory approach.** If a proven entry was used but the result is
  unsatisfactory, ask whether to try another method before analyzing failed routes and choosing an alternative.

"Automatic" means Codex matches the task to the Skill's description and follows its instructions, not
a background service or an enforced hook before every message. Ordinary nontechnical chat is outside
the default trigger scope. If it does not trigger, check that the Skill is enabled and loaded; you can
also explicitly request `jingyan`. See [OpenAI's Skill invocation documentation](https://learn.chatgpt.com/docs/build-skills#how-chatgpt-and-codex-use-skills).

### Global or project Jingyan?

The difference is **scope and storage location**, not quality. Both scopes can hold proven solutions
and failed approaches.

| | Global Jingyan | Project Jingyan |
|---|---|---|
| Scope | Personal knowledge reusable across projects | Knowledge and constraints specific to the current project |
| What to capture | Reusable code, debugging methods, build workflows, and environment-specific failure reasons | Directory structure, module responsibilities, business rules, development conventions, and project-specific failure reasons |
| Storage | `~/.jingyan/` in your user directory (`%USERPROFILE%\.jingyan\` on Windows) | `docs/jingyan/` inside the current project |
| Example | "How to implement a three-column SwiftUI window" | "Which modules own the three columns in this project" |

A simple rule: **save it globally if it still applies in another project; save it in the project if it
depends on that project's context.** "Global" means the current user's local, cross-project library.
It does not mean public sharing or automatic cloud sync.

For a task, the agent first looks for applicable proven entries globally, then applies the current
project's guidance. Specific project conventions take precedence over general global conventions.
It does not search other projects' libraries for the task. When capturing work, explicitly ask for
global or project-level Jingyan; if you leave out the scope, the agent asks first.

### Ask explicitly when you want to capture or update knowledge

Ordinary tasks use the automatic lookup rules above. The prompts below are for explicitly saving,
updating, or organizing resources, not commands you must enter before every task.

**Remember the current project as project Jingyan:**

```text
Summarize this project's directory structure, module responsibilities,
and key development conventions into project-level Jingyan.
```

**Keep a method reusable across projects as global Jingyan:**

```text
Summarize this verified, reusable solution into global Jingyan. Keep the conditions
where it applies, and remove project-specific details and sensitive information.
```

Here are more examples. Replace quoted entry titles with the actual names of your resources.

| What you want to do | What to ask |
|---|---|
| Preserve a working solution | Capture this verified implementation as global Jingyan. Keep reusable code, dependency versions, and applicability; remove project-specific details and sensitive information. |
| Capture this round's failures | Summarize this round's failed attempts into project-level Jingyan. Record what was actually tried, why it failed, and the evidence. Flag uncertain causes for me to judge. |
| Update a specific entry | Update the project entry "Project structure and conventions" with the changes verified in this task, preserving content that still applies. |
| Turn a workflow into a Skill | Turn the entry "Release checklist" into a global Skill. Keep the original entry and do not install the new Skill into other agents yet. |

### Manage your library in the app

The Skill finds and captures knowledge in your conversations. The app makes that knowledge easy to
browse, find, and move between computers.

![Jingyan's English three-column library interface with sample content](docs/images/jingyan-app-en.png)

*Actual English app UI with isolated sample data, not a personal library.*

1. **Browse by type and location.** Filter proven Jingyan, failed Jingyan, or Skills in the sidebar,
   or switch between the global library and registered project libraries.
2. **Read it like notes.** The middle list is newest-first and supports title and body searches.
   The detail pane renders Markdown, highlights code syntax, and shows failure reasons and confidence.
3. **Select multiple resources.** Click for a single selection, Command-click to toggle items, or
   Shift-click to select a range. The toolbar also offers an explicit batch-selection mode.
4. **Transfer and share ZIP packages.** Choose **Import** to open a resource ZIP. Select resources and
   choose **Export**, including from the context menu, to save them with the default name `jingyan.zip`.
   One resource produces one package folder; multiple resources produce sibling folders, with attachments
   preserved. Importing same-named resources asks for replacement confirmation.
5. **Use recoverable deletion.** Choose **Move to Trash** from the context menu and confirm to move
   complete packages to the macOS system Trash, rather than permanently deleting them.
6. **Adjust preferences in Settings.** Use **Settings** at the bottom of the sidebar to change the
   interface language or manage agent Skill installations under **Installation Configuration**.

The app does not directly edit bodies or automatically rewrite entries. Ask your agent to update a
specific entry, then refresh the app. Before sharing a package, check its body and attachments for
secrets, personal paths, and private project information.

### Skill structure

This repository root is the Skill source. There is no Plugin or marketplace wrapper:

```text
jingyan/
├── SKILL.md
├── CAPTURE.md
├── INSTALL.md
├── agents/openai.yaml
└── scripts/jingyan.py
```

After installation, Jingyan appears only as a Skill in compatible agents. For Codex, that means the **Skills** tab, not the **Plugins** tab.

### What it does

- Searches proven Jingyan entries first: the personal checkout `~/.jingyan/.library` and legacy global packages supply the default route, with narrower constraints from `<project>/docs/jingyan/`. Ordinary discovery stays offline.
- Searches `kind: failure` only when no proven Jingyan entry matches, and uses it solely to exclude verified failed routes—never to execute them.
- Asks for user confirmation before trying another method after an unsatisfactory correct route, then adds the rejected route to the exclusions.
- Requires every failure to explain why it failed and preserve evidence. Uncertain causes keep explicit failure-reason confidence for the user to judge; “summarize this attempt's failures” starts capture.
- Never searches other projects recorded in `~/.jingyan/.projects.json`.
- Recognizes Jingyan packages by `JINGYAN.md` and Skill packages by `SKILL.md`.
- Applies project coding conventions before global conventions.
- Requires explicit authorization before updating existing Jingyan content.
- Compares similar resources before creation or promotion.
- Promotes a repeatable Jingyan entry into a sibling Skill package.
- Installs Skills with deterministic hashes, atomic moves, recoverable backups, and `~/.jingyan/.installations.json` records.

### Jingyan record language

New Jingyan records default to English. On the first ordinary capture, Jingyan asks which language to use and saves the answer in `~/.jingyan/.config.json`; installation itself never creates this configuration. The preference is global across compatible Agents.

Inspect, change, or reset it with the published runtime:

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py config show
python3 ~/.jingyan/jingyan/scripts/jingyan.py config set-language zh-CN
python3 ~/.jingyan/jingyan/scripts/jingyan.py config set-language en
python3 ~/.jingyan/jingyan/scripts/jingyan.py config reset-language
```

An explicit request such as “record this one in Chinese” overrides the preference once without changing it. Updating an existing Jingyan entry keeps that document's language unless translation is explicitly requested and authorized.

### Recommended macOS installation

The native **Jingyan** app is the recommended path for a new macOS user. It combines installation and Jingyan management in one self-contained app: installation needs no Python, Git, network connection, administrator password, Plugin, or marketplace registration. macOS 13 or later is required.

1. On this repository's page, open **Releases**, choose the latest stable release, expand **Assets**, and download `Jingyan-<version>-macOS-universal.dmg` (currently `Jingyan-0.2.0-macOS-universal.dmg`). This universal build supports both Apple Silicon (`arm64`) and Intel (`x86_64`) Macs. Compare its SHA-256 checksum with the value in that release's notes when one is published.
2. Open the DMG and drag **Jingyan** to **Applications**.
3. Open **Jingyan**. If no Agent has Jingyan installed yet, the app shows installation onboarding. Leave **Codex** selected; detected Claude Code, WorkBuddy, and CodeBuddy installations are preselected and can be changed.
4. Review the paths and status, then click **Install** or **Update**. That click authorizes only the listed targets. Changed copies are moved to timestamped backups before replacement.
5. After any Agent is installed, the app opens the Jingyan manager; installation remains available under **Settings → Installation Configuration** at the bottom of the sidebar. Start a new task in the target Agent. In Codex, Jingyan appears under **Skills**, never **Plugins**.

The app always publishes the runtime-only Skill to `~/.jingyan/jingyan` first, then installs identical copies into the selected user-level Agent directories. It does not create the record-language configuration; Jingyan asks on the first ordinary capture and defaults to English.

The manager reads the file system directly and uses three columns for the personal library, still-readable legacy global resources, and projects registered by `.projects.json`. Its Proven Jingyan, Failed Jingyan, and Skills categories are derived from each manifest and never written back. Opening a failed route shows that it is exclusion evidence only and asks the reader to check its applicability, failure reason, and confidence. Settings stays pinned to the bottom of the sidebar and contains General, Installation Configuration, Repositories, and App Updates. General can switch the interface among System, Simplified Chinese, and English immediately and persistently without changing the Agent capture language. Every body is rendered as read-only Markdown, fenced code blocks are syntax-highlighted from their language marker, and resources are sorted newest first using `updated_at`, then `created_at`, then file modification time.

App and CLI share one personal Git checkout, `~/.jingyan/.library`, using its `origin` and existing
Git or SSH authentication. Startup checks, automatic updates, and automatic uploads are independent.
Changing the effective remote revokes previous consent. Browse an external Git URL, preview and import
only selected complete packages; cached previews stay out of ordinary search, and importing a Skill
does not deploy it to an Agent. The app bundles Python for both architectures; the standalone CLI
requires Python 3.9+, and library operations require Git. See [library guidance](references/repositories.md)
for exact commands, consent and legacy migration.

App Updates checks automatically by default, once per launch and at most once every 24 hours, using
the public GitHub latest-stable-release API. **Check for Updates…** in the app menu checks manually.
An available update adds a Settings sidebar indicator without navigation or automatic download.
Network, rate-limit, and missing-asset errors are not reported as up to date. Only the exact versioned
universal DMG is selected. **Download DMG** saves to Downloads without overwriting existing files, with
progress and cancellation. The app verifies declared size and GitHub's SHA-256 digest when available
(otherwise it explicitly says no digest is provided), restricts downloads and redirects to trusted HTTPS
hosts, and retains Gatekeeper quarantine metadata. After verification, choose **Open Downloaded DMG**
and drag the app to Applications manually. There is no automatic app replacement or restart, Skill update,
or repository sync. HTTPS and an available digest do not establish Apple notarization or author identity.

Import always accepts one ZIP file whose root contains one or more complete Jingyan or Skill package folders. Same-named resources appear together in a confirmation dialog. Only **Replace** replaces entire packages and their attachments; cancellation leaves originals untouched, and failed replacement attempts restore the originals. Changes after confirmation require a fresh prompt. The dialog supports Simplified Chinese, English, and the system-language setting.

The middle list supports click to select one item, Command-click to toggle items, Shift-click to select a range, and right-click to export or move to Trash. Right-clicking a selected item acts on the selected group; right-clicking an unselected item acts only on that item. Clicking list whitespace clears selection, and refresh or search will not automatically restore that cleared selection. The existing explicit batch-selection mode remains available. Moving resources to Trash requires an English or Chinese confirmation; canceling moves no files.

Export always produces one ZIP: a single resource extracts to one top-level package folder, while multiple resources extract to multiple sibling package folders. Export never overwrites an existing same-named ZIP. Deletion moves the complete package and attachments to the macOS system Trash. Agents remain responsible for capture and content updates.

DMGs provided by this project are ad-hoc signed, contain no personal Developer ID certificate, and
are not notarized by Apple. macOS may say that it cannot verify the developer when you first open a
downloaded copy. Inspect the source or obtain the artifact from a trusted release. If you choose to
trust that build, attempt to open it and then use **System Settings → Privacy & Security → Open Anyway**.
Alternatively, build it yourself using the development instructions below. Ad-hoc signing does not
mean Apple has reviewed or notarized the app. Do not disable Gatekeeper globally.

The first version has no uninstall or restore button. The result screen and `~/.jingyan/.installations.json` report installation and backup paths; preserve newer work and restore a backup manually only after choosing which copy is authoritative.

### Advanced: install the current checkout in Terminal

The terminal fallback first publishes the runtime-only Skill to the flat personal library, then installs that published source into an Agent:

```bash
python3 scripts/jingyan.py deploy . \
  --agent custom \
  --target-root ~/.jingyan \
  --library-root ~/.jingyan

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan \
  --agent codex \
  --scope user \
  --library-root ~/.jingyan
```

Start a new Codex task if the newly installed Skill does not appear immediately. The Codex user installation is `~/.agents/skills/jingyan` and is shown under **Skills**.

`--scope user` makes the Skill available to the current operating-system user across projects. `--scope project` limits it to one project; pass `--project-root` when the current directory is not that project.

### Install from an open-source repository

Clone the repository and run the same commands above. Codex can also use its built-in `$skill-installer`: ask it to install repository path `.` with the name `jingyan`. A Skill is a directory containing `SKILL.md`; a `.skill` archive is not required by the Agent Skills format.

The root installer excludes repository-only files such as `README.md`, `docs/`, `tests/`, `tools/`, and Git metadata from deployment copies. It retains `LICENSE` with the runtime.

### Other compatible agents

Install from the published `~/.jingyan/jingyan` source:

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent claude-code --scope user

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent workbuddy --scope user

python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan --agent codebuddy --scope user
```

The target roots are:

| Agent | User scope | Project scope |
|---|---|---|
| Codex | `~/.agents/skills/` | `<project>/.agents/skills/` |
| Claude Code | `~/.claude/skills/` | `<project>/.claude/skills/` |
| WorkBuddy | `~/.workbuddy/skills/` | `<project>/.agents/skills/` |
| CodeBuddy | `~/.codebuddy/skills/` | `<project>/.codebuddy/skills/` |

For another Agent Skills-compatible host:

```bash
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy \
  ~/.jingyan/jingyan \
  --agent custom \
  --target-root /absolute/path/to/skills
```

### Updating safely

The installer refuses to overwrite different target content. Inspect the source, target, and reported conflict first. Use `--force` only when the update is explicitly authorized; the installer moves the prior target to a timestamped backup and reports its path.

### Development

The CLI requires Python 3.9 or later and uses only the standard library. Building the app requires an
Xcode 26 or later toolchain with the macOS 26 SDK because the source uses Liquid Glass APIs. The
minimum runtime OS remains macOS 13.

Build the native macOS app and DMG on a Mac:

```bash
bash installer/macos/scripts/build-app.sh
bash installer/macos/scripts/build-dmg.sh
```

The artifacts are `dist/Jingyan.app` and `dist/Jingyan-0.2.0-macOS-universal.dmg`. The DMG filename reads
the current app version without bumping it. The app contains both
`arm64` and `x86_64` architectures, which are verified before packaging the DMG. The build script removes
local build paths from the main executable's debug symbols, ad-hoc signs each embedded Mach-O, and
then signs the outer app. It ignores `SIGNING_IDENTITY`, uses no developer certificate, and performs
no notarization or upload. The outer signing command is:

```bash
codesign --force --sign - --timestamp=none "dist/Jingyan.app"
```

`--timestamp=none` explicitly disables the signing timestamp service. Packaging checks verify the
ad-hoc signature and ensure there is no Team ID or developer certificate chain.

Run the offline checks, including Swift tests and localization validation on macOS:

```bash
bash tools/check.sh
```

After building, run `bash installer/macos/Tests/Packaging/test_app_bundle.sh` to verify the app bundle
and `shasum -a 256 dist/Jingyan-0.2.0-macOS-universal.dmg` to produce its checksum. Update tests use mock
network responses without downloading real releases. Installation tests use temporary
directories.

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution instructions and [SECURITY.md](SECURITY.md)
for security reporting.

### Security

Inspect every Skill's manifests, scripts, commands, network behavior, and write effects before installation. Installing or promoting a Skill does not authorize overwriting a different installed copy. The Jingyan Skill adds no Plugin, MCP server, hosted service, authentication flow, or hook to an agent; the macOS manager works directly with local files, while configured remote repository operations and app update features access the network.

### License

MIT

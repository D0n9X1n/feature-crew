# 架构

[English](Architecture)

Feature-Crew 是一组供 Claude Code 使用的 Markdown 提示词，附带三个辅助脚本，不是一个运行中的服务。一个主流程技能 `fc-build-or-fix` 让主会话担任 PM（产品经理）。PM 把每个缺失要素交给一个辅助技能，派发角色子代理，并把每个硬性关卡产物交给另一模型家族的审查者，审查者的身份由会话记录证明。完成的工作交给 `fc-ship`，目标达成后以 `fc-clean` 收尾，删除任务的残留。提示词作为一个插件交付给 Claude Code 和 GitHub Copilot CLI；两个镜像的安装器安装它并删除旧的脚本安装，一个 bash 测试套件和 CI 检查提示词的大小、规则文本、插件包，以及两个安装器是否一致。插件中的一个 SessionStart 钩子会把一段简短的路由指引放进每个会话。

范围：`main` 上的整个仓库，聚焦于构建路径。图用 `/fc-explain` 绘制；每个节点和箭头都能追溯到图后表格中的文件。CI、发布和本 wiki 的发布方式见[开发与发布](Development-and-Release-zh-CN)。

## 构建模块

```mermaid
---
title: "Feature-Crew 构建模块（范围：整个仓库）"
---
flowchart TB
    ci["CI 工作流<br/>PR 和 main 上运行测试，版本标签触发发布"]
    suite["自测套件<br/>行数上限、规则文本、安装器一致性"]
    subgraph fw ["框架提示词及其脚本"]
        other["独立技能<br/>review、explain、update"]
        bof["fc-build-or-fix 主流程<br/>分类器、轨道、关卡、审查者选择器"]
        routed["路由技能<br/>research、grill-me、brainstorm、<br/>second-opinion、debug"]
        roles["角色提示词<br/>architect、developer、两个 QA、tech lead"]
        ship["fc-ship<br/>监视 CI、验证后合并"]
        clean["fc-clean<br/>删除已达成目标的残留"]
        tools["辅助脚本<br/>ci-watch、verify-review、cost-report"]
    end
    inst["安装器<br/>install.sh 与镜像的 install.ps1：<br/>安装插件、迁移"]
    home[("已安装的插件<br/>各 CLI 插件缓存中的 feature-crew")]
    hook["会话路由钩子<br/>hooks/：会话开始时输出路由指引"]
    cc[["Claude Code<br/>加载技能，运行会话与子代理"]]

    ci -->|以严格模式运行| suite
    ci -->|在 Linux 和 Windows 上用桩 CLI 运行迁移测试| inst
    suite -->|断言行数上限和规则文本| fw
    suite -->|运行两套引擎，检查一致性| inst
    other -->|把代码变更交给| bof
    other -->|fc-update 更新插件，再运行 install.sh --check| inst
    bof -->|每个缺失要素调用一个技能| routed
    routed -->|把结果返回调用方| bof
    bof -->|以显式模型覆盖派发| roles
    bof -->|移交已授权的工作| ship
    ship -->|目标达成后移交| clean
    ship -->|用它监视 CI 并记录成本| tools
    bof -->|用它检查每份审查记录| tools
    fw -->|打包成一个插件，由安装器安装| inst
    inst -->|添加市场并安装插件| home
    home -->|由 Claude Code 加载| cc
    home -->|会话开始时运行| hook
    hook -->|注入：代码变更交给 fc-build-or-fix| cc
```

**图例：** 矩形是本仓库中的一组文件，圆柱是用户磁盘上已安装的文件，双边框的方框是外部系统。箭头表示控制流或文件流；每个标签说明沿途发生的事。

**要点：** Claude Code 运行 Markdown、一个输出静态路由指引的会话钩子，以及三个脚本，它们判定代理可能说错的事实；`fc-build-or-fix` 是枢纽。路由技能和角色提示词为它服务，它完成后由 `fc-ship` 接手，目标达成后由 `fc-clean` 删除残留。安装器、测试套件和 CI 负责交付和检查提示词；处理请求时它们都不运行。

**逐步说明**

1. **独立技能把代码变更交给枢纽。** `fc-update` 通过每个 CLI 自己的插件命令更新插件，并报告残留的旧脚本安装。
2. **枢纽一次路由一个缺失要素。** 单个事实直接查找。多处证据交给 `fc-research`，用户拥有的决定交给 `fc-grill-me`，未定的方案交给 `fc-brainstorm`，已选定的重大决定交给 `fc-second-opinion`，无法解释的故障交给 `fc-debug`。每个技能都把结果返回调用方。只有 `fc-grill-me` 可以在另一个技能内部被调用，同一个缺口从不被路由两次。
3. **枢纽派发角色提示词**：任务文本内联粘贴，带显式模型覆盖，并以一行禁止进一步委派的话收尾。
4. **已授权的工作交给 `fc-ship`；目标达成后，`fc-clean` 删除它的残留。**
5. **安装器安装插件。** 对 PATH 上的 `claude` 和 `copilot`，它们添加或更新市场（若市场来自其他来源则替换），安装、启用或更新 `feature-crew`（在 Claude Code 中只在用户作用域），并检查 CLI 列出它为 `"enabled": true`。之后才删除旧的脚本安装：每个旧的 `fc-*` 路径，以及哈希在 [published.sha256][pub] 中的更早文件，但从不经由链接删除，包括链接的前缀。`install.ps1` 能交给 Git Bash 时就交给它，否则运行它自己的、逻辑相同的 PowerShell 版本。
6. **每个 CLI 从自己的插件缓存加载已安装的插件：** 技能用 `fc-*` 名称，代理为 `feature-crew:fc-*`。它如何加载属于 CLI 的行为，不是本仓库的代码。
7. **会话路由钩子把每个会话指向枢纽。** 在 Claude Code 的启动、恢复、`/clear` 和压缩时，以及 Copilot CLI 的会话开始和恢复时，它输出 [routing.json][routing]：代码变更交给 `fc-build-or-fix`，扩大的范围重新路由，交付交给 `fc-ship`。
8. **测试套件和 CI 检查两半：** 行数上限、带删除变异的规则文本、安装器一致性以及 PowerShell 引擎，全部在 `FC_STRICT=1` 下运行。

| 组件 | 职责 | 关键文件 | 证据 |
|---|---|---|---|
| fc-build-or-fix 主流程 | 让主会话担任 PM：对需求分类、选择轨道并执行、执行硬性关卡、选择审查者。进入时加载运行纪律（反馈检查、检查点、最小改动规则、运行时证据）。`fc-pm.md` 只指向这里。 | [SKILL.md][bof], [reference/][ref], [fc-pm.md][pm] | SKILL.md：*Need classifier*、*Step 1*、*Hard gates*；[gates-and-dispatch.md][gates]：*Cross-family audit at hard gates*；[run-discipline.md][run] |
| 路由技能 | 各自解决一个缺失要素并把结果返回调用方；`fc-research` 还有一条针对单个有界问题的聚焦路径 | [research][research], [grill-me][grill], [brainstorm][brain], [second-opinion][second], [debug][debug] | SKILL.md：*Need classifier*；fc-research：*Focused path* |
| 角色提示词 | 子代理简报：architect 写计划（≤500 行），developer 用最小的完整改动完成一个 TDD 任务，`fc-qa-spec` 和 `fc-qa-code` 各返回一个列出全部阻断性问题的结论（`fc-qa-code` 还检查精简和规模），tech lead 整体审查 Complex 工作，designer 编写 UI/UX 设计简报并评审运行中的界面。六个角色都提交了最小权限的 `tools:` 列表和 `disallowedTools: Agent, Skill` | [agents/][agents] | [complex-track.md][complex]：*Flow* |
| fc-ship | 分别请求每项批准，在后台监视一个确切的提交，按仓库自己的方式只合并已验证的 head，可选发布，并移交给 fc-clean | [SKILL.md][ship] | fc-ship：第 1–8 节 |
| 辅助脚本 | `ci-watch.sh` 为一个提交给出一个 CI 结果，并只重新运行从未得到运行器的作业；`verify-review.sh` 说明审查记录是否满足关卡；`cost-report.sh` 写入拉取请求的 `Cost:` 行 | [ci-watch.sh][watch], [verify-review.sh][verify], [cost-report.sh][cost] | 每个脚本的文件头；测试套件 T93、T94、T88 |
| fc-clean | 目标未完成时绝不运行；只删除凭据证明由任务创建的内容，不做备份；其余内容询问一次 | [SKILL.md][clean] | fc-clean：*Goal gate*、*Receipts*、*Remove*、*Keep, ask once, report* |
| 独立技能 | 可选的审查、图示和重装，不在构建路径上 | [fc-review][review], [fc-explain][explain], [fc-update][update] | 各技能的描述或相关技能列表；fc-update 第 2–6 步 |
| 安装器 | 在 PATH 上的每个 CLI 中安装或更新插件，然后删除旧的脚本安装；`--dry-run` 预览，`--check` 只读 | [install.sh][sh], [install.ps1][ps1], [published.sha256][pub] | [使用说明](Usage-zh-CN)：*安装* |
| 已安装的插件 | 各 CLI 插件缓存中的 `feature-crew@feature-crew` | `.claude-plugin/`、`skills/`、`agents/` | [使用说明](Usage-zh-CN)：*安装* |
| 会话路由钩子 | 会话开始时输出一段静态路由指引和一条简短的说人话回答风格规则（用户自己的风格或要求优先），每个宿主的输出键下是同一段文字 | [hooks.json][hooks]、[routing.json][routing] | [使用说明](Usage-zh-CN)：*会话路由*；测试套件 T79 |
| Claude Code | 加载技能（推断），运行会话和子代理，保存会话记录 | 不在本仓库中 | [gate-provenance.md][prov]：*Read the record* |
| 自测套件 | 仅供开发的 bash 检查，任何失败都以非零状态退出；`FC_STRICT=1` 把跳过的检查变成失败 | [framework_test.sh][suite] | 套件的文件头 |
| CI 工作流 | 运行测试套件，验证插件，在 Windows 上测试迁移，发布本 wiki，并发布版本 | [.github/workflows/][wf] | [开发与发布](Development-and-Release-zh-CN) |

## 关键流程：一次 Standard 构建请求

```mermaid
---
title: "Standard 轨道构建请求（范围：一次变更，从请求到清理）"
---
sequenceDiagram
    autonumber
    actor Dev as 开发者
    participant PM as 主会话中的 PM
    participant Sub as 路由技能
    participant Aud as 规格审计者
    participant Rec as 会话记录
    participant QA as fc-qa-code
    participant GH as GitHub PR 与 CI
    Dev->>PM: 用平实的语言描述变更
    opt 缺少事实、决定、方案或故障原因
        PM->>Sub: 为这一个缺口调用一个技能
        Sub-->>PM: 结果返回调用方
    end
    PM->>Dev: 提议 Standard 轨道并说明理由
    Dev-->>PM: 批准或豁免
    PM->>Sub: 先思考：fc-research，然后 fc-brainstorm
    Sub-->>PM: 调研、三种方案和一个推荐
    PM->>Dev: fc-grill-me：方向和未决决定，至少一轮
    Dev-->>PM: 回答，或自主模式下代理自己的决定
    PM->>PM: 起草要点式规格和组件图
    opt 规格触及升级清单
        PM->>Aud: 规格和审计信封，显式模型
        Aud-->>PM: 结论和发现
    end
    PM->>Dev: 规格附业界做法表和选定的方案
    Dev-->>PM: 批准或豁免
    PM->>PM: TDD、全量测试、用户可见时附运行时证据
    PM->>Rec: 读取记录的作者模型
    Note over PM,Rec: 候选 = 按本地模型列表和 API 排序<br/>审查者 = 第一个不属于作者家族的候选<br/>不可用、受限或拒绝时切换（从零重启，不改本地记录）
    PM->>QA: 规格和提交范围，one-clue 模式，显式模型
    QA-->>PM: 一个结论，列出全部阻断性问题
    PM->>Rec: 读取审查者记录
    alt 记录不满足 SKILL.md 中的关卡规则
        PM->>QA: 换下一个不属于作者家族的候选；没有剩余候选时记录 GATE UNSATISFIED
    else 已验证跨家族审查者
        PM->>PM: 修复阻断性问题，其余附理由接受，最多三轮
    end
    Note over PM,GH: fc-ship 在主会话中运行<br/>提交、推送、PR、合并、发布分别需要批准
    PM->>GH: 推送分支，打开 PR，一个后台 ci-watch.sh
    GH-->>PM: 针对该确切 head 的一个明确结果
    alt 结果为 failed
        PM->>Sub: 把失败日志证据交给 fc-debug
        Sub-->>PM: 根因和回归测试方案
    else 已验证 head 的结果为 passed，合并已批准
        PM->>GH: 按仓库的方式合并，锁定已验证的 head
        GH-->>PM: 状态 MERGED 和合并提交
    end
    PM->>PM: 目标达成：fc-clean 删除有凭据的残留，询问一次，报告
```

**图例：** 小人是一个人，方框是软件参与者。实线箭头是请求或动作；虚线箭头是回复。`opt`、`alt` 和 `par` 标记可选、分支和并行步骤。编号与逐步说明对应。

**要点：** 一次 Standard 请求要经过四个用户检查点：轨道、提问、规格，以及每个交付步骤；自主会话由代理自己回答并报告。它还需要两项任何批准都无法豁免的证明：粘贴的全量测试输出，以及由另一模型家族的审查者检查的规格符合性，其中家族来自会话记录，而不是请求的模型名。

**逐步说明**

- **1–3 进入。** 插件的会话钩子，以及本仓库中的 `CLAUDE.md`，让主流程成为任何构建、修复或变更的第一步。PM 自己查找单个事实，把其他任何缺口交给恰好一个技能。
- **4–5 轨道。** Standard 适合一个连贯的功能。变更触及升级清单时排除 Just Do It：运行时行为、配置、认证、密钥、持久化、公共 API、部署行为，或删除、削弱检查。Light 接手其中小的运行时和配置变更。
- **6–14 规格。** 先思考：PM 按 [industry-survey.md][survey] 通过 `fc-research` 调研业界做法，每条结论都注明 URL、发布者和日期，若更好的方案需要放宽某条既定需求，就写成一行取舍，由用户决定；然后 `fc-brainstorm` 返回三种方案和一个推荐，`fc-grill-me` 用至少一轮提问确定方向和未决决定。要点式规格列出目的、文件、组件图、3–8 条行为、必须通过的测试命令和非目标。头脑风暴的方案就是设计的第二意见；只有在明确跳过之后，才改由盲审第二设计者给出。触及升级清单的规格在用户批准前由另一家族的审查者审计；删除或削弱检查的规格还要写明还有什么覆盖它。
- **15 构建。** 写失败的测试，观察失败，写最少的代码，观察通过，重构；然后运行全量测试并粘贴输出，用户可见的变更还要附运行时证据。在基线提交上已经失败的测试套件按 [checks.md][checks] 与基线比较；修改 CI 工作流时还会加载 [ci-changes.md][cichanges]。
- **16–21 关卡。** 作者的家族来自会话记录中记录的模型，而不是请求的别名。`fc-qa-code` 以 one-clue 模式审查规格符合性和代码。审查者的记录是否满足关卡，只由 [gates-and-dispatch.md][gates] 中的规范规则（*Cross-family audit at hard gates*）决定，PM 在每次派发、审计或判定之前加载它，Just Do It 从不加载它；如果审查者不可用、出错、触达限额，或其记录不合格，就由下一个不属于作者家族的候选接替；已验证的结论有效。遇到安全、护栏或内容过滤拒绝时，丢弃拒绝或半途输出，不修改任何进度文件、插件文件或本地工作记录，跳过本次派发已尝试过的候选，按优先级规则在会话内存中降低拒绝候选的优先级，并用下一个不属于作者家族的未尝试候选从零重启（没有剩余候选时记录 `GATE UNSATISFIED`；绝不回退到作者家族）。非关卡和编写派发中上报到调度器的故障也适用同样的从零切换，不改变主会话模型，若工作区文件已被修改则停止并报告受阻；被丢弃的编写尝试只有在记录和工作区状态均证明零改动时才不计入作者集合（缺失或不可读的记录使来源保持未知），而未上报失败就完成的宿主原生派发内回退无法被调度器拦截，但其实际服务的全部模型仍计入来源。`verify-review.sh` 必须先对该记录打印 `PASS`。普通用户在受支持的环境中会遇到的问题，或安全、数据丢失、规格方面的问题，才会阻断；其他问题可以附上记录的理由接受。第三轮是最后一轮。

- **22–28 交付。** `fc-ship` 在一个问题里请求所有缺失的批准，推送，并在该确切提交上运行一个后台 `ci-watch.sh`。只有 `passed` 允许合并。失败交给 `fc-debug`，并在构建关卡下修复。合并前它记录成本，重新检查 head 并确认其包含 base；用 `--match-head-commit` 合并，方式依次为仓库的书面规则、对来自另一个仓库的同步使用合并提交、或 squash，然后确认状态为 MERGED 且合并后的树等于 head 的树。目标达成后，`fc-clean` 删除任务凭据覆盖的内容，并对其余内容询问一次。

| 参与者 | 在此流程中的职责 | 关键文件 |
|---|---|---|
| 开发者 | 陈述需求；批准或豁免轨道和规格；批准每个交付步骤 | — |
| 主会话中的 PM | 运行主流程，然后运行 `fc-ship`；编写规格，在 Standard 中也编写代码；选择并验证审查者 | [fc-build-or-fix][bof], [fc-ship][ship] |
| 路由技能 | 填补一个缺口；`fc-debug` 还负责诊断 CI 失败 | [fc-debug][debug] 以及其他路由技能 |
| 规格审计者 | 审查触及升级清单的规格 | [SKILL.md][bof]：*Standard*，第 3 步 |
| 会话记录 | 证明哪个模型作答的唯一可接受证据 | [gate-provenance.md][prov] |
| fc-qa-code | Standard 的规格与代码合并审查，给出一个结论 | [fc-qa-code.md][qacode] |
| fc-designer | 仅用于新界面、新布局或新交互：设计简报和一个用完即弃的渲染预览，由用户在批准规格时确认（自主模式下，每个可请求的模型都必须批准），QA 之前评审运行中的界面 | [fc-designer.md][designer] |
| GitHub PR 与 CI | 目标项目的 PR 和检查，用 `gh` 驱动 | [fc-ship][ship] |

**其他轨道**

| 轨道 | 与 Standard 的区别 |
|---|---|
| Just Do It | 自动选择。不需要批准、规格、派发或 QA，但仍要先写失败的测试并粘贴验证结果；如果探查发现风险，就升级为 Standard。 |
| Light | 对原因已知的、小的、可撤销的运行时或配置变更自动选择。不需要批准、规格、调研或方案小组；需要一个失败的测试、全量测试，以及另一家族的一次 `fc-qa-code` 审查。 |
| Complex | 一份经过交叉审计的规格文档（≤1000 词）；由 `fc-architect` 写的计划（≤500 行），附盲审第二设计、计划审计和批准；每个任务一个 `fc-developer`，只有在三个或更多独立任务时才并行；每个任务都有 `fc-qa-spec` 和 `fc-qa-code`；合并前需要 `fc-tech-lead` 批准。见 [complex-track.md][complex]。 |
| 对 Feature-Crew 本身的修改 | 最多 Standard，并遵守行数上限。见 [meta-work-cap.md][meta]。 |

## 硬性关卡与原则

以下关卡在满足前阻止继续推进：

1. Standard 和 Complex 的轨道批准，除非已豁免
2. Standard 和 Complex 的规格批准，除非已豁免
3. Complex 的计划批准，除非已豁免
4. 每个完成声明都有观察到的验证证据，且全量测试通过，或只在基线提交同样失败之处失败
5. 实现与批准的规格一致
6. 合并 Complex 工作前需要 Tech Lead 批准

验证、规格符合性和 Complex 的 Tech Lead 批准不能豁免。文件数只是警告信号：跨多个文件的低风险镜像修改可以是 Just Do It，而一行的运行时、配置、API 或部署修改不能；其中运行时或配置修改可以是 Light。规范的关卡和升级清单在 [fc-build-or-fix SKILL.md][bof] 中，审查者规则在 [gates-and-dispatch.md][gates] 中；本节只做概括。

在每个轨道上都成立的原则：

- **TDD**：没有先观察到失败的测试，就不写生产代码；文档先写客观的验收检查。
- **先验证再声明**：粘贴输出，不要描述输出。
- **根因优先**：三次修复失败就要重新思考。
- **不猜测**：事实去查，决定去问。
- **YAGNI**：只构建被要求的东西。
- **跨平台一致**：`install.sh` 和 `install.ps1` 一起发布。

## 已验证事实、推断与未知项

**已在仓库中验证**

- Claude Code 运行 Markdown 形式的十一个技能、十一个参考文件和七个角色提示词，一个输出静态 JSON 文件的会话钩子，以及三个辅助脚本。其他代码是两个安装器、测试套件、CI 工作流，以及 wiki 发布器和检查器。
- 角色提示词和技能都不带 `model` 键，因此主代理运行用户选择的模型。代理的 frontmatter 已提交到仓库：`name`、`description`，六个被派发的角色还有 `tools:` 列表和 `disallowedTools: Agent, Skill`；每次编写或审查派发都显式设置模型。[gates-and-dispatch.md][gates] 中的 *Cheaper workers* 是编写默认规则的唯一例外：它只涉及搜索和低风险的 Complex 开发任务，从不涉及审查。
- 关卡失败即关闭：来源未知会让关卡不满足，单独运行的 `/fc-review` 或 `/fc-second-opinion` 不能替代关卡。
- `/fc-review` 无论差异大小，每次审查都至少派发一个由选择器选定模型的审查视角（lens）；主会话自己写的笔记标注为同会话，永远不算作独立审查。
- 套件的规则文本检查只能证明规则存在，不能证明其含义；套件的文件头就是这么说的。
- 编排层（`fc-pm.md` 加上每个 `SKILL.md`）上限 600 行，框架总量上限 1500 行，低于行数棘轮基线，并有词数上限。

**推断**

- 在本仓库之外，只有当 Claude Code 把某个平实语言请求匹配到主流程的描述时，请求才会到达主流程。仓库只能表明这一意图，无法强制。
- 在 Standard 中，PM 会话自己编写代码：构建步骤没有指定 developer；派发用于调研、头脑风暴小组、可选的规格审计和 `fc-qa-code`。
- Claude Code 和 Copilot CLI 从各自的插件缓存加载插件的 `skills/` 和 `agents/`。

**未知**

- 由哪种代理类型运行盲审第二设计者；`design-check.md` 没有指定。
- 模型是否遵循这些提示词：套件检查的是提示词文本和安装器，不是真实运行。
- 会话记录的字段是否一直准确；`gate-provenance.md` 称之为内部的、未公开的格式。
- 如果 `fc-pm` 仍被作为子代理派发会怎样：插件把它注册为 `feature-crew:fc-pm`，而它的描述和提示词说它只作为主会话运行。
- Claude Code 是否执行 `disallowedTools`：一份仍未关闭的上游报告 [anthropics/claude-code#94202](https://github.com/anthropics/claude-code/issues/94202) 说列出的工具仍可能加载，而 Copilot CLI 会忽略这个字段；`tools:` 允许列表和每个关卡上的记录检查才是真正起作用的控制。

## 从哪里开始阅读

1. [fc-build-or-fix SKILL.md][bof]：约 90 行的控制模型；它按需加载的关卡、派发和 QA 规则在 [gates-and-dispatch.md][gates] 中。
2. [run-discipline.md][run]、[design-check.md][design]，然后是 [gate-provenance.md][prov]。
3. [complex-track.md][complex]：完整流水线。
4. [fc-qa-code.md][qacode] 和 [fc-developer.md][dev]：被派发的角色收到什么、返回什么。
5. [fc-ship SKILL.md][ship]，然后是 [ci-watch.sh][watch]：合并路径。
6. [install.sh][sh]，然后是 [framework_test.sh][suite] 的开头：提示词如何交付，以及通过的测试套件能证明和不能证明什么。

[bof]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/SKILL.md
[ref]: https://github.com/D0n9X1n/feature-crew/tree/main/skills/fc-build-or-fix/reference
[run]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/run-discipline.md
[design]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/design-check.md
[checks]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/checks.md
[cichanges]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/ci-changes.md
[watch]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/ci-watch.sh
[verify]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/verify-review.sh
[cost]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/cost-report.sh
[prov]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/gate-provenance.md
[survey]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/industry-survey.md
[complex]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/complex-track.md
[gates]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/gates-and-dispatch.md
[meta]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-build-or-fix/reference/meta-work-cap.md
[pm]: https://github.com/D0n9X1n/feature-crew/blob/main/agents/fc-pm.md
[agents]: https://github.com/D0n9X1n/feature-crew/tree/main/agents
[dev]: https://github.com/D0n9X1n/feature-crew/blob/main/agents/fc-developer.md
[qacode]: https://github.com/D0n9X1n/feature-crew/blob/main/agents/fc-qa-code.md
[designer]: https://github.com/D0n9X1n/feature-crew/blob/main/agents/fc-designer.md
[research]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-research/SKILL.md
[grill]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-grill-me/SKILL.md
[brain]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-brainstorm/SKILL.md
[second]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-second-opinion/SKILL.md
[debug]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-debug/SKILL.md
[ship]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-ship/SKILL.md
[clean]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-clean/SKILL.md
[review]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-review/SKILL.md
[explain]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-explain/SKILL.md
[update]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-update/SKILL.md
[sh]: https://github.com/D0n9X1n/feature-crew/blob/main/install.sh
[ps1]: https://github.com/D0n9X1n/feature-crew/blob/main/install.ps1
[pub]: https://github.com/D0n9X1n/feature-crew/blob/main/published.sha256
[suite]: https://github.com/D0n9X1n/feature-crew/blob/main/tests/framework_test.sh
[wf]: https://github.com/D0n9X1n/feature-crew/tree/main/.github/workflows
[hooks]: https://github.com/D0n9X1n/feature-crew/blob/main/hooks/hooks.json
[routing]: https://github.com/D0n9X1n/feature-crew/blob/main/hooks/routing.json

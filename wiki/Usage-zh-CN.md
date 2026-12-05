# 使用说明

[English](Usage)

如何安装、运行和更新 Feature-Crew。返回[首页](Home-zh-CN)。

## 安装

Feature-Crew 是一个同时用于 Claude Code 和 GitHub Copilot CLI 的插件。可以装在其中一个或两个里：

```bash
claude plugin marketplace add D0n9X1n/feature-crew
claude plugin install feature-crew@feature-crew
copilot plugin marketplace add D0n9X1n/feature-crew
copilot plugin install feature-crew@feature-crew
```

也可以在克隆的仓库里运行 `./install.sh`（macOS / Linux / Git Bash / WSL）或 `.\install.ps1`（原生 Windows PowerShell）：它会在 PATH 上找到的每个 CLI 中安装或更新插件，然后从 `~/.claude` 删除旧的脚本安装。旧的 `fc-*` 代理和技能即使被修改过也会删除，因为它们会代替插件里的版本运行；更早的文件只有在哈希证明是 Feature-Crew 写入时才删除。不会经由链接删除任何内容，无论链接的是前缀、`agents` 还是 `skills`；其中旧的 `fc-*` 条目会被报告。旧文件或文件夹无法读取或删除时，运行在任何改动之前以退出码 2 停止。如果系统之后仍拒绝删除或读取（不可变文件、文件锁、运行期间的变化），运行会列出剩下的内容并以退出码 1 结束；处理后再运行一次即可。在 Claude Code 中它只管理用户作用域的安装，项目自己的 Feature-Crew 设置保持不变。参数：`--dry-run`、`--check`、`--uninstall`、`--prefix DIR`、`--source SRC`；`install.ps1` 还接受 `-DryRun`、`-Check`、`-Uninstall`、`-Prefix DIR`、`-Source SRC`。

技能保留原名，例如 `/fc-build-or-fix`。代理注册为 `feature-crew:fc-*`，例如 `feature-crew:fc-qa-code`。

**已知限制。**
- 旧的 `fc-*` 技能文件夹会整个删除；其中在运行期间变得不可读的文件也会随之删除。
- 原生 Windows 无法预先检查权限，因此无法删除的文件只会在运行期间发现（退出码 1）。
- Claude Code 每个市场名称只保留一个来源：如果某个项目从另一个来源声明了 `feature-crew`，切换你的安装来源也会改变项目的来源，`--uninstall` 会移除项目的安装，但项目设置保留。
- 从 Git URL 添加的 Copilot 市场按 Copilot 显示的 `URL:` 标签匹配；这一路径只用桩 CLI 测试过。

## 描述需求

不需要了解斜杠命令。Feature-Crew 会区分可以直接查到的事实、需要多方来源的证据、由用户决定的事项、尚未解决的方案、对已选定重大决定的对抗性信心检查，以及无法解释的故障。第一种它直接查找，其余的交给相应的技能。一个子技能解决一类问题后返回发起它的流程，该流程继续执行，不会递归调用，也不会对未变化的缺口重复处理。

精确的分类器只在 `skills/fc-build-or-fix/SKILL.md` 中写一次；本页不重复它。也可以直接使用这些命令：`/fc-research`、`/fc-grill-me`、`/fc-brainstorm`、`/fc-debug`、`/fc-explain`、`/fc-build-or-fix`、`/fc-ship`、`/fc-clean`、`/fc-review`、`/fc-second-opinion` 和 `/fc-update`。

## 先思考再构建

在构建 Standard 或 Complex 变更之前，Feature-Crew 先用 `/fc-research` 调研问题，用 `/fc-brainstorm` 比较三种方案，再用 `/fc-grill-me` 向你提问：至少一轮，问未决的决定，没有未决问题时用一个问题确认计划。Just Do It 变更（明显、低风险、可撤销）跳过这一步。要为某个变更跳过它，请明确说出来，例如“跳过调研”或“不用问了，直接做”；代理会说明跳过了什么。“开始吧”只批准计划，不跳过任何步骤。测试、跨家族审查和规格检查始终运行。

在 Claude Code 的 `/goal` 或 Copilot CLI 的 autopilot 会话中，或在你说“你全权处理”之后，代理不再向你提问，直到该目标的清理和最终报告完成。调研和头脑风暴照常运行。它用自己的推荐回答自己的问题、代你豁免需要你批准的事项，把每一项记录为它自己的决定，并在最后报告。它不能豁免跨家族审查、Tech Lead 批准、验证、规格符合性或宿主权限。它也不会豁免界面预览：它能请求的每个模型（包括它自己）都会盲审预览，只有每个不同的模型都批准同一个最终版本，预览才通过；否则它停止该界面步骤，把预览留给你。遇到提供方的安全、护栏或内容过滤拒绝时，非目标模式的交互式会话（包括说过“你全权处理”的普通会话）一律停止并告知你，不会派发给其他模型；在活跃的 `/goal` 或 autopilot 中，仅当可信提供方元数据明确授权回退到目标模型、发送前路由能保证送达该模型、无宿主或护栏禁止、且尚未产生输出或工具副作用时，才会用未修改的请求自动重试，校验实际记录的模型与该授权目标一致（不一致时停止且不再继续派发），并将该步骤后续任何故障切换同样限定在提供方授权的目标内，否则同样安全停止且零替代派发（在 Claude Code 和 Copilot CLI 上，即使处于目标模式也不会重试安全拒绝；记录中的模型建议不是重发许可）。对于无法撤销的操作，它选择安全的做法：保留你说明的需求，不超过大小上限，保留无法证明由自己创建的残留，只有在目标涵盖交付时才合并或发布。仅开启 Claude Code 的 auto 模式不算：Feature-Crew 仍会提问。

Claude Code 和 Copilot CLI 在拒绝后不会重发请求。历史不完整、尝试无法验证或先前限制仍然有效时，必须停止该步骤。只有由宿主执行的交接才可能满足独立的授权条件；会话记录本身不能授权。

## 设计界面

当 Standard 或 Complex 变更改动了用户能看到的界面时，`fc-designer` 角色会参与两次。计划之前，它先读你现有的界面和设计系统，再把一份设计简报写进规格：目标用户和主要任务、4–6 个颜色 token、字体角色、间距和字号比例、每种状态（空、加载、错误、成功、禁用、悬停、焦点），以及在 1440、768、375 px 下的 2–3 种布局。它还会渲染一个用完即弃的预览：放在临时文件夹里的一个 HTML 文件，在这三种宽度和 200% 文字下并排展示这些方案，带上极端的真实内容和关键状态，开头写明目标、要你做的那一个决定，以及不在范围内的内容。你在批准规格时一并确认其中一个方案。预览的代码永远不进入生产。它还会点名要避免的 AI 通用默认样式，比如处处用 Inter、紫色渐变、奶油底配赤陶色点缀，以及 SaaS 卡片套件。构建之后，它用这三种宽度的截图评审运行中的界面，对照设计简报、Nielsen 可用性原则和 WCAG 2.2 AA，要求 axe 零违规，并用键盘走一遍。它还会检查这些宽度之间的尺寸和 200% 文字、每个拖拽操作都有单指针替代方式（WCAG 2.5.7）、登录不需要认知测试（WCAG 3.3.8），以及颜色从来不是唯一的信号。评审由另一模型家族运行。没有运行环境时，它报告“无法验证”，不会直接通过。设计简报还会写明你的产品独有的特点，为极端的真实内容做准备（很长和很短的文本、emoji、从右到左的文字、很大的数字、很长的列表、翻译），并拒绝更多通用默认样式，比如渐变文字和卡片套卡片。评审还增加一条底线，它可以提出问题，但单独不会阻断：浏览器默认样式已按主题设置、每个决策点的选项少、行长易读、有真正的减少动效替代方案、触控和文字缩放可用，以及结果是你的产品特有的。这些检查改编自 [Impeccable](https://github.com/pbakaus/impeccable)（Apache-2.0）。你明确的偏好或现有设计系统始终优先于它的默认值。改变界面外观或行为的变更永远不是 Just Do It；只有拼写等机械性的文字修正仍然适用，并且不经过设计师。

## 最小改动与审查

每个写代码的角色，不论是 PM 会话还是 developer 子代理，都采用第一个能完整解决问题的方案：跳过没人要求的东西，复用代码库已有的部分，其次是标准库，再次是已安装的依赖（绝不为几行代码新增依赖），然后是一行清楚的代码，最后才写新代码。它仍然要覆盖改动涉及的每个调用方、测试和测试数据，在根源处一次修好 bug，并且绝不删减信任边界上的校验、防止数据丢失的错误处理、安全、无障碍、失败的测试，以及你要求的任何内容。测试绝不会为了省行数而缩减。有已知限制的刻意捷径要带一条 `shortcut:` 注释，写明限制和何时升级。审查者把标注过的捷径当作决定，`/fc-review` 可以把所有标注列成一张台账，并标出没写升级条件的那些。

QA 和 `/fc-review` 还会多看两个视角：精简（不该存在的代码、可以复用的辅助函数或库、应该合并的近似副本）和规模（它们假设的负载、竞态、只增不减的列表、每项一次查询）。精简或规模问题永远不会挤掉正确性、安全或测试缺口问题。`/fc-review` 先说明这次改动做了什么，把问题按“必须修”“应该修”“可以改”统一编号，方便你回答“修 2 和 5”，最后给出结论和一行 `Not checked:`。每份最终报告都以未检查的内容收尾。这些做法改编自 [Ponytail](https://github.com/DietrichGebert/ponytail)（MIT）。

## 会话路由

技能只有在模型选择时才会运行，所以代码变更可能跳过 `/fc-build-or-fix`，尤其是一个小请求逐渐扩大成新仓库、重构或发布时。插件的 SessionStart 钩子会把一段简短的路由约定放进会话：在 Claude Code 中是启动、恢复、`/clear` 和压缩时；在 GitHub Copilot CLI 中是会话开始和恢复时。它输出 [routing.json](https://github.com/D0n9X1n/feature-crew/blob/main/hooks/routing.json)：把代码变更指向 `/fc-build-or-fix`，任务中途范围扩大时重新路由，推送、合并、发布和清理用 `/fc-ship`，跳过流程的工作在推送前用 `/fc-review`。需要证据的问题交给 `/fc-research`，方案选择交给 `/fc-brainstorm`，无法解释的故障交给 `/fc-debug`，简单问题直接回答；自主会话按上面的“先思考再构建”处理。它还设定了一种说人话的回答风格，取自 [caveman](https://github.com/JuliusBrussee/caveman) 和 [shuorenhua（说人话）](https://github.com/MrGeDiao/shuorenhua) 技能：先给答案，用你的语言；句子短、用词常见；删掉客套和废话，但保留每个事实、限定条件和否定；代码和报错原样保留；安全警告和破坏性操作的确认要写完整；只删冗余，不删推理。你自己的输出风格或明确要求优先于它。这段文字只是指引，不是强制：它让路由更可能发生，但不能保证。要关闭它，用 `claude plugin disable feature-crew@feature-crew` 或 `copilot plugin disable feature-crew@feature-crew` 停用插件。

**已知限制。**
- Copilot CLI 在压缩后没有可用的钩子来源，所以压缩后的 Copilot 会话只依靠技能描述（[copilot-cli#5225](https://github.com/github/copilot-cli/issues/5225)）。Copilot 交互式 `/clear` 后是否会重新注入这段文字尚未测试；只有会话开始和恢复经过验证。
- 原生 Windows 上的 Claude Code 需要 Git for Windows 才能运行这个钩子。没有 Git Bash 时，Claude Code 在 PowerShell 中运行钩子，钩子读不到自己的安装路径；它会失败，但不会阻塞会话。

## 清理

目标达成后，Feature-Crew 以 `/fc-clean` 收尾。只要 `/goal` 或 Copilot autopilot 的目标尚未达成，它就不会运行。它先归档成果：按授权提交、推送、合并，并向你报告。然后只删除任务能证明由自己创建的内容：临时根目录、worktree、已合并的分支、stash、后台进程和过期的远程跟踪引用，不做备份。未提交、未合并、正在使用或来源不明的内容都会保留，并在一个问题里列出。你也可以运行 `/fc-clean` 或说“清理一下”来手动启动它。

## 更新

运行 `/fc-update`。它通过每个 CLI 自己的命令更新插件，报告已安装的版本，并报告 `~/.claude` 中残留的旧脚本安装；用 `./install.sh --dry-run` 然后 `./install.sh` 删除它。之后开启新会话，或在 Claude Code 中运行 `/reload-plugins`。

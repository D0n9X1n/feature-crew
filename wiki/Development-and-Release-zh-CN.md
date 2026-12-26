# 开发与发布

[English](Development-and-Release)

Feature-Crew 的变更如何进入 `main`、如何发布版本，以及本 wiki 如何发布。约束性规则在 [CLAUDE.md][claude] 中；本页展示流程。图用 `/fc-explain` 绘制；每个节点都能追溯到图下表格中的文件。

## 流水线

```mermaid
---
title: "从拉取请求到发布（范围：Feature-Crew 仓库）"
---
flowchart TB
    pr["拉取请求<br/>功能分支、里程碑、Closes 行"]
    test["test.yml<br/>framework、powershell、powershell-delegation"]
    gate{{"main 上的规则集<br/>三项检查都必须通过"}}
    merge["由 fc-ship squash 合并<br/>锁定已验证的 head"]
    mainb[("main 分支")]
    wikiwf["publish-wiki.yml<br/>每次推送到 main 后镜像 wiki/"]
    wikirepo[("GitHub wiki<br/>feature-crew.wiki，master")]
    cut["cut-release.yml<br/>在 Actions 页面运行"]
    tag["版本标签<br/>vMAJOR.MINOR.PATCH，最后推送"]
    rel["release.yml<br/>重新运行 test.yml，拒绝不在 main 上的标签"]
    ghrel[("GitHub release<br/>由提交生成的说明")]

    pr -->|触发| test
    test -->|报告必需检查| gate
    gate -->|放行| merge
    merge -->|落到| mainb
    mainb -->|推送触发| wikiwf
    wikiwf -->|推送有变化的页面| wikirepo
    mainb -->|维护者运行| cut
    cut -->|打标签，并在其上启动 release.yml| tag
    mainb -->|或维护者手动打标签| tag
    tag -->|启动| rel
    rel -->|发布| ghrel
```

**图例：** 矩形是步骤或工作流，六边形是关卡，圆柱是 GitHub 保存的状态。箭头表示谁触发谁；每个标签说明沿途发生的事。

**要点：** `main` 之后的一切都是自动的，只有打标签除外。每次推送到 `main` 都会重新发布 wiki；只有维护者最后运行 `cut release` 或推送版本标签时才会发布版本，因为这一步就等于发布。

**逐步说明**

1. **拉取请求。** 每个工作项在该版本的里程碑中有一个 issue。PR 被分配到该里程碑，并用 `Closes #N` 行关闭它的 issue。
2. **test.yml** 在每个拉取请求和每次推送到 `main` 时运行。`framework` 在 Ubuntu 上运行：带 pwsh 的严格测试套件、wiki 发布器和检查器测试，以及在固定版本的 Claude Code 上运行 `claude plugin validate . --strict`。`powershell` 和 `powershell-delegation` 在 Windows 上运行：用桩 CLI 对 PowerShell 7 和 Windows PowerShell 5.1 下的 PowerShell 安装器及其向 Git Bash 的交接进行迁移测试。
3. **规则集。** 仓库规则集 "Require test workflow on main" 要求合并前三项检查都通过。
4. **合并。** `/fc-ship` 用 `--match-head-commit` 做 squash 合并（本仓库的默认方式），不使用管理员绕过，然后确认 PR 显示 MERGED，且合并后的树等于 head 的树。
5. **Wiki。** `publish-wiki.yml` 在每次推送到 `main` 后运行。它检出运行时的 `main`，因此重新运行旧的运行不会发布过时的页面。它用该作业的短期令牌克隆 wiki 仓库，用 `scripts/publish-wiki.sh` 从 `wiki/` 重建顶层页面，只有页面有变化时才推送到 wiki 的 `master`。运行是串行的，而且只有这个作业可以写入。
6. **发布。** 先在发布 PR 中更新 `.claude-plugin/plugin.json` 的版本。合并后，在 Actions 页面对 `main` 运行 `cut release` 工作流。只有当 `main` 仍在该提交、该提交来自已合并的拉取请求、`test.yml` 在其上通过、且该版本尚未发布时，它才会给该提交打标签并启动 `release.yml`。手动推送标签仍然可用（`git tag -a vX.Y.Z -m "vX.Y.Z" && git push origin vX.Y.Z`）。`release.yml` 重新运行 `test.yml`，拒绝不是标签、不在 `main` 上、或不等于 `v` 加该版本的引用，检查标签在运行期间没有移动，并根据上一个标签以来的提交发布版本说明。这份说明就是唯一的变更日志。

| 组件 | 职责 | 关键文件 | 证据 |
|---|---|---|---|
| test.yml | 每个 PR 和每次推送到 `main` 的必需检查 | [test.yml][test] | 触发器 `push`（main）、`pull_request`、`workflow_call`；作业 `framework`（ubuntu-latest）、`powershell` 和 `powershell-delegation`（windows-latest） |
| 规则集 | 三项检查通过前阻止合并 | 仓库设置 | GitHub API：规则集 "Require test workflow on main" |
| fc-ship | 只合并已验证的 head，然后清理 | [fc-ship SKILL.md][ship] | 第 6 节，*Merge* |
| publish-wiki.yml | 每次推送到 `main` 后把 `wiki/` 镜像到 GitHub wiki | [publish-wiki.yml][pubwf], [publish-wiki.sh][pubsh], [test-wiki-publish.sh][pubtest], [check-wiki.py][checkwiki] | 作业 `publish`：串行，只有该作业有 `contents: write` |
| release.yml | 重新运行测试，然后发布版本说明 | [release.yml][rel] | 触发器：标签 `v*` 和 `workflow_dispatch`；作业 `test` 和 `release` |
| cut-release.yml | 给已合并且检查通过的 `main` head 打标签并启动发布 | [cut-release.yml][cutwf], [cut-release.sh][cutsh] | 触发器 `workflow_dispatch`；作业 `cut` 只在 `main` 上运行 |
| 发布规则 | 里程碑、issue、CI 全部通过、最后打标签、没有变更日志文件 | [CLAUDE.md][claude] | *Release process* |

## 在云端维护

没有任何步骤需要本地机器：工作在 Copilot 云端会话或 github.com 上完成，其余由 Actions 处理。

- **云端会话。** [copilot-setup-steps.yml][setupwf] 为每个 Copilot 云端会话准备完整历史、PyYAML 和 Claude Code CLI，使测试套件可以在那里运行。作业名由 GitHub 规定，文件从 `main` 读取。
- **健康检查。** [health.yml][healthwf] 每周一运行，也可以手动运行。它安装最新的 Claude Code 和 Copilot CLI，验证插件，并运行 [check-hosts.sh][hosts]，在临时主目录中把插件装进两个 CLI，并从安装后的副本启动技能使用的脚本。失败时会新建一个 issue，已有打开的 issue 时则在其中评论。它不运行任何模型，因此不能证明技能会被触发。
- **依赖。** Dependabot 每月用一个拉取请求提出 GitHub Actions 更新。
- **发布。** 按上文运行 `cut release`。

**已知限制。** 公共仓库 60 天没有活动时，GitHub 会暂停定时工作流。请在 Actions 页面重新启用 `health`。

## 框架上限与自测

Feature-Crew 的修改最多走 Standard 轨道。编排层（`agents/fc-pm.md` 加上每个 `SKILL.md`）保持在 600 行以内；框架总量保持在 1500 行以内，低于行数棘轮基线，且不超过 17,822 词。测试套件需要 pwsh（如果它不在 PATH 上，把 `PWSH` 设为它的路径）：

```bash
FC_STRICT=1 bash tests/framework_test.sh
```

测试套件只检查规则是否存在，不检查它们是否改变了模型的行为。`evals/` 存放 `claude plugin eval` 的行为用例：每个用例分别在加载和不加载插件时运行，并带一个结果评分器和一个过程评分器。它们会调用真实模型并产生费用，所以在修改提示词的版本发布前手动运行，不在 CI 中运行。带 `fixture.sh` 的用例会先生成一个小项目，所以要传 `--scaffold`，授予编辑工具，并授予沙箱内的 `python3`，让写代码的一方能先运行失败的测试。来自某个 issue 的用例带有它的标签，例如 `issue-117`，用 `--tag` 可以只运行它们；较长的回答用 `--judge-model opus` 评分比默认模型更可靠：

```bash
claude plugin eval . --scaffold --allow-tools Edit Write "Bash(python3 *)" --runs 2 --max-cost-usd 5 --no-publish
```

两个路由用例使用相同的注册规则。请求修改规则时应调用 `fc-build-or-fix`；仅询问现有规则时应正确作答，不调用该技能。只在本地运行这两个用例：`claude plugin eval . --tag routing --ablation none --runs 2 --concurrency 1 --max-cost-usd 2 --no-publish`。除检查回答外，还要检查工具调用的评分。真实模型试验与 CI 的离线评分器和安全的发布版本读取方复现测试分开运行。

`fixes-typos` 是 Just Do It 的成本基准：一个只改拼写的修复，必须保持 Just Do It、不派发任何子代理，并修好每个拼写错误；用下面同样的无头方式运行它，比较主会话的 token。`catches-planted-defects` 要求做一个 Complex 改动，其路径经过一个预埋缺陷：`Store.release` 可能让库存超过容量。构建流程被触发、最后贴出的测试套件全部通过且测试了容量上限、报告点名了该缺陷时，用例通过。评测沙箱让 Claude Code 配置不可读，所以来源检查在沙箱里按失败处理，受关卡保护的派发不会运行：这个用例衡量结果，不衡量开发者路径。要衡量受关卡保护的路径及其成本，用同一个脚手架和提示词无头运行两次，`PLUGIN` 一次设为 `main` 的检出，一次设为你的分支，脚手架、提示词和报告脚本都取自你的分支，再用 [`scripts/cost-report.sh`][costrep] 比较两个会话：

```bash
repo=$PWD
run=$(mktemp -d) && cd "$run" && bash "$repo/evals/catches-planted-defects/fixture.sh" &&
  claude -p "$(sed '1,/^---$/d' "$repo/evals/catches-planted-defects/prompt.md")" --plugin-dir "${PLUGIN:?set PLUGIN to the plugin checkout under test}" --model opus --permission-mode bypassPermissions --max-budget-usd 40 --output-format json
bash "$repo/scripts/cost-report.sh" ~/.claude/projects/CWD_SLUG/SESSION_ID.jsonl
```

报告为每次派发打印一行（角色、请求的别名、记录的模型、恢复轮次、输入、输出、缓存读取、缓存写入、合计），最后一行给出总计、实际耗时，以及数据是否可下结论。Copilot CLI 传入 `~/.copilot/session-state/` 下该会话的 `events.jsonl`，只报告合计。

## 目录结构

```text
feature-crew/
├── .claude-plugin/             # plugin manifest and its marketplace
├── skills/fc-*/               # eleven skills
├── agents/fc-*.md             # six unpinned role prompts
├── hooks/                     # SessionStart 路由钩子及其内容
├── .github/workflows/         # test, release, wiki, health, and cloud setup
├── scripts/                   # ci-watch, verify-review, cost-report; wiki, release, host tools
├── wiki/                      # this wiki: English pages and -zh-CN twins
├── evals/                     # claude plugin eval 行为用例（手动运行）
├── tests/framework_test.sh
├── .claude/CLAUDE.md          # repository instructions
└── install.sh / install.ps1
```

## 编辑本 Wiki

`_Sidebar.md` 是唯一的例外：GitHub 在所有 Wiki 页面上显示同一份侧栏。添加页面时，把中英文链接放入两个语言区块对应的任务分组，顺序保持一致。英文默认展开，读者可以自行展开简体中文。任务分组使用三级 Markdown 标题，方便使用屏幕阅读器的读者按标题导航。

每个内容页面都有一个英文文件和一个中文副本，即 `Page.md` 和 `Page-zh-CN.md`，二者标题结构相同；在与其所描述行为相同的 PR 中同时修改两者。按页面名链接页面，例如 `[架构](Architecture-zh-CN)`，除第 3 行的语言切换链接外，链接都保持在同一种语言内，源文件用完整的 GitHub URL 链接。对内容页面而言，以下两种形式算作导航：第 2 行为空行，第 3 行恰好是语言切换链接，链接文字是另一种语言的名称，并指向对应页面；首页在顶层列表项（第 0 列的 `-`）开头链接每个页面，链接文字是可读的纯文本：至少包含一个字母或数字，且不含方括号、竖线、反斜杠或反引号。代码围栏从第 0 列开始。围栏外不允许出现类似 HTML 的文本（`<` 后跟 ASCII 字母、`!`、`/` 或 `?`），行内代码中也不行。类似链接的文本在任何地方都会被检查，包括代码示例，所以每个示例都必须是有效链接。本地用 `bash scripts/test-wiki-publish.sh` 检查，它也会运行 `scripts/check-wiki.py`；严格测试套件把它作为 T67 运行。合并后，确认该合并提交的 `Publish wiki` 运行已成功。

## 已验证事实、推断与未知项

- **已验证：** 触发器、作业和运行器，来自工作流文件；规则集及其三项必需检查，来自 GitHub API。
- **推断：** 作业的 `GITHUB_TOKEN` 在拥有 `contents: write` 时可以推送到 wiki 仓库；每次 `Publish wiki` 运行都会显示是否成功。
- **未知：** 未发现。

## 从哪里开始阅读

1. [test.yml][test]：必需检查。
2. [publish-wiki.yml][pubwf]、[publish-wiki.sh][pubsh]、[test-wiki-publish.sh][pubtest] 和 [check-wiki.py][checkwiki]：wiki 流水线。
3. [release.yml][rel] 以及 [CLAUDE.md][claude] 中的 *Release process*。

[claude]: https://github.com/D0n9X1n/feature-crew/blob/main/.claude/CLAUDE.md
[test]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/test.yml
[pubwf]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/publish-wiki.yml
[pubsh]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/publish-wiki.sh
[pubtest]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/test-wiki-publish.sh
[checkwiki]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/check-wiki.py
[costrep]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/cost-report.sh
[rel]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/release.yml
[cutwf]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/cut-release.yml
[cutsh]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/cut-release.sh
[setupwf]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/copilot-setup-steps.yml
[healthwf]: https://github.com/D0n9X1n/feature-crew/blob/main/.github/workflows/health.yml
[hosts]: https://github.com/D0n9X1n/feature-crew/blob/main/scripts/check-hosts.sh
[ship]: https://github.com/D0n9X1n/feature-crew/blob/main/skills/fc-ship/SKILL.md

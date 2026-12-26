# Development and Release

[简体中文](Development-and-Release-zh-CN)

How a change to Feature-Crew reaches `main`, how a release is cut, and how this wiki is published. The binding rules are in [CLAUDE.md][claude]; this page shows the flow. The diagram was drawn with `/fc-explain`; each node traces to the files in the table below it.

## Pipeline

```mermaid
---
title: "From pull request to release (scope: Feature-Crew repository)"
---
flowchart TB
    pr["Pull request<br/>feature branch, milestone, Closes lines"]
    test["test.yml<br/>framework, powershell, powershell-delegation"]
    gate{{"Ruleset on main<br/>all three checks required"}}
    merge["Squash merge by fc-ship<br/>pinned to the verified head"]
    mainb[("main branch")]
    wikiwf["publish-wiki.yml<br/>mirrors wiki/ after every push to main"]
    wikirepo[("GitHub wiki<br/>feature-crew.wiki, master")]
    cut["cut-release.yml<br/>run from the Actions tab"]
    tag["Version tag<br/>vMAJOR.MINOR.PATCH, pushed last"]
    rel["release.yml<br/>reruns test.yml, refuses tags not on main"]
    ghrel[("GitHub release<br/>notes built from commits")]

    pr -->|triggers| test
    test -->|reports required checks| gate
    gate -->|allows| merge
    merge -->|lands on| mainb
    mainb -->|push triggers| wikiwf
    wikiwf -->|pushes changed pages| wikirepo
    mainb -->|maintainer runs| cut
    cut -->|tags, then starts release.yml on| tag
    mainb -->|or maintainer tags by hand| tag
    tag -->|starts| rel
    rel -->|publishes| ghrel
```

**Legend:** a rectangle is a step or workflow, the hexagon is a gate, and a cylinder is state GitHub holds. Arrows show what triggers what; each label says what happens along it.

**Takeaway:** everything after `main` is automatic except the tag. Every push to `main` republishes the wiki; a release happens only when a maintainer runs `cut release` or pushes a version tag, last, because that publishes.

**Walkthrough**

1. **Pull request.** Each work item has an issue in the version's milestone. The PR is assigned to the milestone and closes its issues with `Closes #N` lines.
2. **test.yml** runs on every pull request and every push to `main`. `framework` runs on Ubuntu: the strict suite with pwsh, the wiki publisher and checker test, and `claude plugin validate . --strict` on a pinned Claude Code. `powershell` and `powershell-delegation` run on Windows: a migration test with stub CLIs for the PowerShell installer under PowerShell 7 and Windows PowerShell 5.1, and for its hand-off to Git Bash.
3. **Ruleset.** The repository ruleset "Require test workflow on main" requires all three checks before a merge.
4. **Merge.** `/fc-ship` squash-merges, which is this repository's default, with `--match-head-commit` and no admin bypass, then confirms the PR shows MERGED and that the merged tree equals the head tree.
5. **Wiki.** `publish-wiki.yml` runs after each push to `main`. It checks out `main` as it is at run time, so re-running an older run cannot publish stale pages. It clones the wiki repository with the job's short-lived token, rebuilds the top-level pages from `wiki/` with `scripts/publish-wiki.sh`, and pushes to the wiki's `master` only when a page changed. Runs are serialized, and only this job may write.
6. **Release.** Bump the version in `.claude-plugin/plugin.json` in the release PR first. After the merge, run the `cut release` workflow on `main` from the Actions tab. It refuses unless `main` is still at that commit, the commit is a merged pull request, `test.yml` passed on it, and the version is unreleased; then it tags the commit and starts `release.yml`. Pushing the tag by hand still works (`git tag -a vX.Y.Z -m "vX.Y.Z" && git push origin vX.Y.Z`). `release.yml` reruns `test.yml`, refuses a ref that is not a tag, is not on `main`, or does not equal `v` plus that version, checks that the tag did not move during the run, and publishes a release body built from the commits since the previous tag. That body is the only changelog.

| Component | Job | Key files | Evidence |
|---|---|---|---|
| test.yml | Required checks for every PR and every push to `main` | [test.yml][test] | triggers `push` (main), `pull_request`, `workflow_call`; jobs `framework` (ubuntu-latest), `powershell` and `powershell-delegation` (windows-latest) |
| Ruleset | Blocks a merge until the three checks pass | repository settings | GitHub API: ruleset "Require test workflow on main" |
| fc-ship | Merges only the verified head, then cleans up | [fc-ship SKILL.md][ship] | section 6, *Merge* |
| publish-wiki.yml | Mirrors `wiki/` to the GitHub wiki after every push to `main` | [publish-wiki.yml][pubwf], [publish-wiki.sh][pubsh], [test-wiki-publish.sh][pubtest], [check-wiki.py][checkwiki] | job `publish`: serialized, `contents: write` on this job only |
| release.yml | Reruns the tests, then publishes the release body | [release.yml][rel] | triggers: tags `v*` and `workflow_dispatch`; jobs `test` and `release` |
| cut-release.yml | Tags a merged, green `main` head and starts the release | [cut-release.yml][cutwf], [cut-release.sh][cutsh] | trigger `workflow_dispatch`; job `cut` runs only on `main` |
| Release rules | Milestone, issues, green CI, tag last, no changelog file | [CLAUDE.md][claude] | *Release process* |

## Maintaining from the cloud

No step needs a local machine: work happens in Copilot cloud sessions or on github.com, and Actions does the rest.

- **Cloud sessions.** [copilot-setup-steps.yml][setupwf] gives each Copilot cloud session full history, PyYAML, and the Claude Code CLI, so the suite can run there. GitHub fixes the job name and reads the file from `main`.
- **Health.** [health.yml][healthwf] runs every Monday and on demand. It installs the newest Claude Code and Copilot CLI, validates the plugin, and runs [check-hosts.sh][hosts], which installs the plugin in both CLIs in temporary homes and starts the skills' scripts from the installed copy. A failure opens one issue, or comments on the open one. It runs no model, so it cannot show that a skill triggers.
- **Dependencies.** Dependabot proposes GitHub Actions updates once a month in one pull request.
- **Release.** Run `cut release`, as described above.

**Known limit.** GitHub pauses scheduled workflows in a public repository after 60 days without activity. Enable `health` again from the Actions tab.

## Framework caps and self-test

Feature-Crew changes are Standard-track maximum. Orchestration (`agents/fc-pm.md` plus every `SKILL.md`) stays ≤600 lines; the framework total stays ≤1500 lines, under the ratcheted line baseline, and at most 17,822 words. The suite needs pwsh (set `PWSH` to its path if it is not on PATH):

```bash
FC_STRICT=1 bash tests/framework_test.sh
```

The suite checks that rules are present, not that they change what the model does. `evals/` holds behavior cases for `claude plugin eval`: each runs with and without the plugin, with a result grader and a process grader. They call real models and cost money, so they run by hand before a release that changes prompts, not in CI. Cases with a `fixture.sh` seed a small project with a scaffold script, so pass `--scaffold`, grant the edit tools, and grant a sandboxed `python3` so the writer can run its failing test first. Cases that came from an issue carry its tag, such as `issue-117`, so `--tag` runs only those; `--judge-model opus` grades the longer answers more reliably than the default:

```bash
claude plugin eval . --scaffold --allow-tools Edit Write "Bash(python3 *)" --runs 2 --max-cost-usd 5 --no-publish
```

The routing pair asks about the same inline signup rule. A change request should call `fc-build-or-fix`; a question about the current rule should answer correctly without calling that skill. To run only those two cases on the local checkout: `claude plugin eval . --tag routing --ablation none --runs 2 --concurrency 1 --max-cost-usd 2 --no-publish`. Inspect the tool-call grades as well as the answers. These live trials are separate from the offline CI grader and the safe release-version reader replay.

`fixes-typos` is the Just Do It cost benchmark: a spelling-only fix that must stay Just Do It, dispatch nothing, and fix every typo; run it headless the same way as below to compare main-session tokens. `catches-planted-defects` asks for a Complex change whose path runs through a planted defect: `Store.release` can push stock above capacity. It passes when the build flow fires, the last pasted suite is green and tests the capacity limit, and the report names the defect. The eval sandbox makes Claude Code configuration unreadable, so provenance checks fail closed there and gated dispatches never run: the case measures the outcome, not the developer path. To measure the gated path and its cost, run the same scaffold and prompt headless with `PLUGIN` set once to a `main` checkout and once to your branch, taking the fixture, prompt, and report script from your branch, and compare the two sessions with [`scripts/cost-report.sh`][costrep]:

```bash
repo=$PWD
run=$(mktemp -d) && cd "$run" && bash "$repo/evals/catches-planted-defects/fixture.sh" &&
  claude -p "$(sed '1,/^---$/d' "$repo/evals/catches-planted-defects/prompt.md")" --plugin-dir "${PLUGIN:?set PLUGIN to the plugin checkout under test}" --model opus --permission-mode bypassPermissions --max-budget-usd 40 --output-format json
bash "$repo/scripts/cost-report.sh" ~/.claude/projects/CWD_SLUG/SESSION_ID.jsonl
```

The report prints one row per dispatch (role, requested alias, recorded model, resumed turns, input, output, cache read, cache write, total) and a run line with the totals, the wall clock, and whether the data is conclusive. For Copilot CLI, pass that session's `events.jsonl` under `~/.copilot/session-state/`; it reports totals only.

## Layout

```text
feature-crew/
├── .claude-plugin/             # plugin manifest and its marketplace
├── skills/fc-*/               # eleven skills
├── agents/fc-*.md             # six unpinned role prompts
├── hooks/                     # SessionStart routing hook and its payload
├── .github/workflows/         # test, release, wiki, health, and cloud setup
├── scripts/                   # ci-watch, verify-review, cost-report; wiki, release, host tools
├── wiki/                      # this wiki: English pages and -zh-CN twins
├── evals/                     # claude plugin eval behavior cases (run by hand)
├── tests/framework_test.sh
├── .claude/CLAUDE.md          # repository instructions
└── install.sh / install.ps1
```

## Editing this wiki

`_Sidebar.md` is the one exception: GitHub shows it on every wiki page. Put each new page in the matching task group in both language sections, in the same order. English starts expanded; readers can open Simplified Chinese with the other disclosure. Use level-three Markdown headings for the task groups so screen-reader users can navigate them.

Every content page has an English file and a Chinese twin, `Page.md` and `Page-zh-CN.md`, with the same headings; change both in the same PR as the behavior they document. Link pages by page name, for example `[Architecture](Architecture)`, keep links within one language except the switch link on line 3, and link source files by full GitHub URL. On content pages, navigation counts in two forms: line 3, after a blank line 2, is exactly the switch link, labeled with the other language's name and pointing to the twin; and Home links each page at the start of a top-level bullet (a `-` at column 0) with a plain readable label: at least one letter or digit, and no bracket, pipe, backslash, or backtick. Code fences start at column 0. HTML-like text (`<` before an ASCII letter, `!`, `/`, or `?`) is not allowed outside fences, not even in inline code. Link-shaped text is checked everywhere, code examples included, so every example must be a valid link. Check locally with `bash scripts/test-wiki-publish.sh`, which also runs `scripts/check-wiki.py`; the strict suite runs it as T67. After merging, confirm that the `Publish wiki` run for the merge commit succeeded.

## Verified facts, inferences, and unknowns

- **Verified:** the triggers, jobs, and runners, from the workflow files; the ruleset and its three required checks, from the GitHub API.
- **Inferred:** the job's `GITHUB_TOKEN` with `contents: write` can push to the wiki repository; each `Publish wiki` run shows whether it did.
- **Unknown:** none found.

## Where to start reading

1. [test.yml][test]: the required checks.
2. [publish-wiki.yml][pubwf], [publish-wiki.sh][pubsh], [test-wiki-publish.sh][pubtest], and [check-wiki.py][checkwiki]: the wiki pipeline.
3. [release.yml][rel] and the *Release process* in [CLAUDE.md][claude].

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

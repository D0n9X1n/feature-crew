# Architecture

[简体中文](Architecture-zh-CN)

Feature-Crew is a set of Markdown prompts for Claude Code with three helper scripts, not a running service. One playbook skill, `fc-build-or-fix`, makes the main session the PM (product manager). The PM routes each missing ingredient to one helper skill, dispatches role subagents, and sends every hard-gate artifact to a reviewer from another model family, proven from the session transcript. Finished work goes to `fc-ship`, and an achieved goal ends with `fc-clean`, which removes the task's leftovers. The prompts ship as one plugin for Claude Code and GitHub Copilot CLI; two mirrored installers install it and remove an old script install, and a bash suite plus CI check the prompts' size and rule text, the plugin package, and that the two installers match. One SessionStart hook in the plugin puts a short routing pointer into every session.

Scope: the whole repository on `main`, focused on the build path. The diagrams were drawn with `/fc-explain`; each node and arrow traces to the files in the table after its diagram. CI, releases, and this wiki's publishing are on [Development and Release](Development-and-Release).

## Building blocks

```mermaid
---
title: "Feature-Crew building blocks (scope: whole repository)"
---
flowchart TB
    ci["CI workflows<br/>tests on PR and main, releases on version tag"]
    suite["Self-test suite<br/>line caps, rule text, installer parity"]
    subgraph fw ["Framework prompts and their scripts"]
        other["Standalone skills<br/>review, explain, update"]
        bof["fc-build-or-fix playbook<br/>classifier, tracks, gates, reviewer selector"]
        routed["Routed skills<br/>research, grill-me, brainstorm,<br/>second-opinion, debug"]
        roles["Role prompts<br/>architect, developer, two QA, tech lead"]
        ship["fc-ship<br/>watch CI, verified merge"]
        clean["fc-clean<br/>removes an achieved goal's leftovers"]
        tools["Helper scripts<br/>ci-watch, verify-review, cost-report"]
    end
    inst["Installers<br/>install.sh and mirrored install.ps1:<br/>install the plugin, migrate"]
    home[("Installed plugin<br/>feature-crew in each CLI's plugin cache")]
    hook["Session routing hook<br/>hooks/: prints the routing pointer at session start"]
    cc[["Claude Code<br/>loads skills, runs sessions and subagents"]]

    ci -->|runs in strict mode| suite
    ci -->|runs migration tests with stub CLIs on Linux and Windows| inst
    suite -->|asserts line caps and rule text| fw
    suite -->|runs both engines, checks parity| inst
    other -->|send code changes to| bof
    other -->|fc-update updates the plugin, then runs install.sh --check| inst
    bof -->|invokes one skill per missing ingredient| routed
    routed -->|returns result to caller| bof
    bof -->|dispatches with explicit model override| roles
    bof -->|hands off authorized work| ship
    ship -->|hands off once the goal is achieved| clean
    ship -->|watches CI and records the cost with| tools
    bof -->|checks each review record with| tools
    fw -->|packaged as one plugin, installed by| inst
    inst -->|adds the marketplace and installs the plugin| home
    home -->|loaded by| cc
    home -->|runs at session start| hook
    hook -->|injects: code changes go to fc-build-or-fix| cc
```

**Legend:** a rectangle is a group of files in this repository, the cylinder is installed files on the user's disk, and the double-bordered box is an external system. Arrows show control or file flow; each label says what happens along it.

**Takeaway:** Claude Code runs Markdown, one session hook that prints a static routing pointer, and three scripts that decide facts an agent could misstate; `fc-build-or-fix` is the hub. Routed skills and role prompts feed it, `fc-ship` takes over when it finishes, and `fc-clean` removes the leftovers once the goal is achieved. The installers, the suite, and CI ship and check the prompts; none of them runs while a request is handled.

**Walkthrough**

1. **Standalone skills send code changes to the hub.** `fc-update` updates the plugin through each CLI's own plugin commands and reports any old script install.
2. **The hub routes one missing ingredient at a time.** A single fact is looked up directly. Evidence from several places goes to `fc-research`, a user-owned decision to `fc-grill-me`, an open approach to `fc-brainstorm`, a chosen consequential decision to `fc-second-opinion`, and an unexplained failure to `fc-debug`. Each returns its result to the caller. Only `fc-grill-me` may be called from inside another skill, and the same gap is never routed twice.
3. **The hub dispatches role prompts** with the task text pasted inline, an explicit model override, and a closing line that forbids further delegation.
4. **Authorized work goes to `fc-ship`; once the goal is achieved, `fc-clean` removes its leftovers.**
5. **The installers install the plugin.** For each of `claude` and `copilot` on PATH they add or update the marketplace (replacing one registered from another source), install, enable, or update `feature-crew` (in Claude Code at user scope only), and check that the CLI lists it `"enabled": true`. Only then do they remove an old script install: every old `fc-*` path, and older files whose hash is in [published.sha256][pub], never through a link, including a linked prefix. `install.ps1` hands off to Git Bash when it can and otherwise runs its own PowerShell copy of the same logic.
6. **Each CLI loads the installed plugin** from its plugin cache: skills by their `fc-*` names, agents as `feature-crew:fc-*`. How it does so is CLI behavior, not code in this repository.
7. **The session routing hook points each session at the hub.** At startup, resume, `/clear`, and compaction in Claude Code, and at session start and resume in Copilot CLI, it prints [routing.json][routing]: code changes go to `fc-build-or-fix`, grown scope is re-routed, and delivery goes to `fc-ship`.
8. **The suite and CI check both halves:** line caps, rule text with removal mutations, installer parity, and the PowerShell engine, all under `FC_STRICT=1`.

| Component | Job | Key files | Evidence |
|---|---|---|---|
| fc-build-or-fix playbook | Makes the main session the PM: classifies the need, picks a track, runs it, enforces the hard gates, and selects reviewers. Loads run discipline (feedback checks, a checkpoint, the smallest-change rules, runtime proof) at entry. `fc-pm.md` only points here. | [SKILL.md][bof], [reference/][ref], [fc-pm.md][pm] | SKILL.md: *Need classifier*, *Step 1*, *Hard gates*; [gates-and-dispatch.md][gates]: *Cross-family audit at hard gates*; [run-discipline.md][run] |
| Routed skills | Each resolves one missing ingredient and returns it to the caller; `fc-research` also has a focused path for one bounded question | [research][research], [grill-me][grill], [brainstorm][brain], [second-opinion][second], [debug][debug] | SKILL.md: *Need classifier*; fc-research: *Focused path* |
| Role prompts | Subagent briefs: the architect writes a plan (≤500 lines), the developer does one TDD task with the smallest complete change, `fc-qa-spec` and `fc-qa-code` each return one verdict that lists every blocking finding (`fc-qa-code` also checks lean and scale), the tech lead reviews Complex work as a whole, and the designer writes the UI/UX brief and critiques the running UI. All six carry a committed least-privilege `tools:` list and `disallowedTools: Agent, Skill` | [agents/][agents] | [complex-track.md][complex]: *Flow* |
| fc-ship | Asks for each approval separately, watches one exact commit in the background, merges only the verified head by the repository's own method, optionally releases, and hands off to fc-clean | [SKILL.md][ship] | fc-ship: sections 1–8 |
| Helper scripts | `ci-watch.sh` names one CI outcome for one commit and reruns only jobs that never got a runner; `verify-review.sh` says whether a review record satisfies the gate; `cost-report.sh` writes the pull request's `Cost:` line | [ci-watch.sh][watch], [verify-review.sh][verify], [cost-report.sh][cost] | the header of each script; suite T93, T94, T88 |
| fc-clean | Never runs while the goal is unfinished; removes only what a receipt proves the task created, with no backups; asks once about the rest | [SKILL.md][clean] | fc-clean: *Goal gate*, *Receipts*, *Remove*, *Keep, ask once, report* |
| Standalone skills | Opt-in review, diagrams, and reinstall, outside the build path | [fc-review][review], [fc-explain][explain], [fc-update][update] | each skill's description or related-skills list; fc-update steps 2–6 |
| Installers | Install or update the plugin in each CLI on PATH, then remove an old script install; `--dry-run` previews and `--check` is read-only | [install.sh][sh], [install.ps1][ps1], [published.sha256][pub] | [Usage](Usage): *Install* |
| Installed plugin | `feature-crew@feature-crew` in each CLI's plugin cache | `.claude-plugin/`, `skills/`, `agents/` | [Usage](Usage): *Install* |
| Session routing hook | Prints one static routing pointer and a short plain-answer style rule, which the user's own style or request overrides, at session start, the same text under each host's output key | [hooks.json][hooks], [routing.json][routing] | [Usage](Usage): *Session routing*; suite T79 |
| Claude Code | Loads the skills (inferred), runs the session and subagents, and records transcripts | not in this repository | [gate-provenance.md][prov]: *Read the record* |
| Self-test suite | Dev-only bash checks that exit nonzero on any failure; `FC_STRICT=1` turns skipped checks into failures | [framework_test.sh][suite] | the suite's header |
| CI workflows | Run the suite, validate the plugin, test migration on Windows, publish this wiki, and cut releases | [.github/workflows/][wf] | [Development and Release](Development-and-Release) |

## Key flow: a Standard build request

```mermaid
---
title: "Standard-track build request (scope: one change, request to cleanup)"
---
sequenceDiagram
    autonumber
    actor Dev as Developer
    participant PM as PM in the main session
    participant Sub as Routed skill
    participant Aud as Spec auditor
    participant Rec as Session records
    participant QA as fc-qa-code
    participant GH as GitHub PR and CI
    Dev->>PM: describe the change in plain words
    opt a fact, decision, approach, or failure is missing
        PM->>Sub: invoke one skill for that one gap
        Sub-->>PM: result returns to the caller
    end
    PM->>Dev: propose Standard track, with reason
    Dev-->>PM: approve, or waive
    PM->>Sub: think first: fc-research, then fc-brainstorm
    Sub-->>PM: survey, three approaches, a recommendation
    PM->>Dev: fc-grill-me: direction and open decisions, at least one round
    Dev-->>PM: answers, or the agent's own calls under autonomy
    PM->>PM: draft bullet spec and component map
    opt spec touches the escalation list
        PM->>Aud: spec and audit envelope, explicit model
        Aud-->>PM: verdict and findings
    end
    PM->>Dev: spec with prior-art table and the chosen approach
    Dev-->>PM: approve, or waive
    PM->>PM: TDD, full suite, runtime proof when user-visible
    PM->>Rec: read recorded author model
    Note over PM,Rec: candidates = ranked from local model lists and APIs<br/>reviewer = first candidate outside the author family<br/>failover on unavailable, limit, or refusal (clean restart, local records untouched)
    PM->>QA: spec and commit range, one-clue mode, explicit model
    QA-->>PM: one verdict, every blocking finding listed
    PM->>Rec: read the reviewer record
    alt the record fails the gate rule in SKILL.md
        PM->>QA: next candidate outside the author family, or GATE UNSATISFIED when none is left
    else cross-family reviewer verified
        PM->>PM: fix what blocks, accept the rest with a reason, max three rounds
    end
    Note over PM,GH: fc-ship runs in the main session<br/>commit, push, PR, merge, release are separate approvals
    PM->>GH: push branch, open PR, one background ci-watch.sh
    GH-->>PM: one named outcome for that exact head
    alt outcome is failed
        PM->>Sub: route failed-log evidence to fc-debug
        Sub-->>PM: root cause and regression-test recipe
    else passed on the verified head, merge approved
        PM->>GH: merge by the repository's method, pinned to the verified head
        GH-->>PM: state MERGED and the merge commit
    end
    PM->>PM: goal achieved: fc-clean removes receipted leftovers, asks once, reports
```

**Legend:** the stick figure is a person and the boxes are software participants. A solid arrow is a request or action; a dashed arrow is a reply. `opt`, `alt`, and `par` mark optional, alternative, and parallel steps. The numbers match the walkthrough.

**Takeaway:** a Standard request passes four user checkpoints: the track, the grill, the spec, and each ship step; an autonomous session answers them itself and reports. It also needs two proofs that no approval can waive: pasted full-suite output, and spec compliance checked by a reviewer from another model family, where the family comes from the session transcript rather than the requested model name.

**Walkthrough**

- **1–3 Entry.** The plugin's session hook, and `CLAUDE.md` in this repository, make the playbook the first step for any build, fix, or change. The PM looks up single facts itself and sends any other gap to exactly one skill.
- **4–5 Track.** Standard fits one coherent feature. Just Do It is ruled out when the change touches the escalation list: runtime behavior, config, auth, secrets, persistence, public API, deploy behavior, or removing or weakening a check. Light takes the small runtime and config changes from that list.
- **6–14 Spec.** Think first: the PM surveys industry practice through `fc-research` per [industry-survey.md][survey], where every claim cites a URL, publisher, and date and a better approach that needs a stated requirement relaxed becomes a trade-off row the user decides; then `fc-brainstorm` returns three approaches and a recommendation, and `fc-grill-me` settles the direction and open decisions in at least one round. The bullet spec lists purpose, files, a component map, 3–8 behaviors, the must-pass suite command, and non-goals. The panel is the design's second opinion; only after an explicit skip does a blind second designer run instead. A spec that touches the escalation list is audited by a reviewer from another family before the user approves it; a spec that removes or weakens a check also names what still covers it.
- **15 Build.** Failing test, observed failure, minimal code, observed pass, refactor; then the full suite with pasted output, and runtime proof for user-visible changes. A suite that already fails on the base commit is compared with it by [checks.md][checks]; edits to CI workflows also load [ci-changes.md][cichanges].
- **16–21 Gate.** The author's family comes from the model the transcript recorded, not the requested alias. `fc-qa-code` reviews spec compliance and code in one-clue mode. Whether the reviewer's record satisfies the gate is decided only by the canonical rule in [gates-and-dispatch.md][gates] (*Cross-family audit at hard gates*), which the PM loads before every dispatch, audit, or verdict and which Just Do It never loads; if the reviewer is unavailable, errors, hits a limit, or its record fails, the next candidate outside the author family takes over; a verified verdict stands. On a safety, safeguard, or content-filter refusal, discard any refused or partial output, leave progress files, plugin files, and local work records untouched, skip already-tried candidates, deprioritize the refusing candidate in session memory per the precedence rule, and restart from zero on the next untried candidate outside the author family (`GATE UNSATISFIED` if none remain; never fall back to the author's family). The same clean-slate failover applies to surfaced failures in non-gate and authoring dispatches without changing the main session's model, stopping blocked if workspace files were already modified; a discarded authoring attempt leaves the author set only when its record and workspace state prove zero artifact changes (missing/unreadable records keep provenance unknown), and uninterrupted native within-dispatch harness fallback cannot be intercepted while all its serving models join provenance. `verify-review.sh` must print `PASS` for the record first. A finding blocks when a normal user on a supported setup would meet it, or when it is a security, data-loss, or spec problem; any other may be accepted with a recorded reason. The third round is the last.

- **22–28 Ship.** `fc-ship` asks for every missing approval in one question, pushes, and runs one background `ci-watch.sh` on that exact commit. Only `passed` allows the merge. A failure goes to `fc-debug` and is fixed under the build gates. Before merging it records the cost, re-checks the head, and confirms it contains the base; it merges with `--match-head-commit` by the repository's written rule, a merge commit for a sync from another repository, or a squash, then confirms MERGED and that the merged tree equals the head. Once the goal is achieved, `fc-clean` removes what the task's receipts cover and asks once about the rest.

| Participant | Job in this flow | Key files |
|---|---|---|
| Developer | States the need; approves or waives the track and spec; approves each ship step | — |
| PM in the main session | Runs the playbook, then `fc-ship`; writes the spec and, in Standard, the code; selects and verifies reviewers | [fc-build-or-fix][bof], [fc-ship][ship] |
| Routed skill | Fills one gap; `fc-debug` also diagnoses CI failures | [fc-debug][debug] and the other routed skills |
| Spec auditor | Reviews a spec that touches the escalation list | [SKILL.md][bof]: *Standard*, step 3 |
| Session records | The only accepted proof of which model answered | [gate-provenance.md][prov] |
| fc-qa-code | Standard's combined spec and code review, one verdict | [fc-qa-code.md][qacode] |
| fc-designer | Only for a new screen, layout, or interaction: a brief and a throwaway rendered preview the user confirms with the spec (under autonomy, every requestable model must approve it), then a critique of the running UI before QA | [fc-designer.md][designer] |
| GitHub PR and CI | The target project's PR and checks, driven with `gh` | [fc-ship][ship] |

**Other tracks**

| Track | How it differs from Standard |
|---|---|
| Just Do It | Picked automatically. No approval, spec, dispatch, or QA, but still a failing test first and pasted verification; moves up to Standard if exploration finds risk. |
| Light | Picked automatically for a small, reversible runtime or config change with a known cause. No approval, spec, research, or panel; a failing test, the full suite, and one `fc-qa-code` review from another family. |
| Complex | A cross-audited spec doc (≤1000 words); a plan from `fc-architect` (≤500 lines) with a blind second design, a plan audit, and approval; `fc-developer` per task, in parallel only at three or more independent tasks; `fc-qa-spec` and `fc-qa-code` per task; `fc-tech-lead` approval before merge. See [complex-track.md][complex]. |
| Changes to Feature-Crew itself | Standard at most, within the line caps. See [meta-work-cap.md][meta]. |

## Hard gates and principles

These block forward motion until satisfied:

1. Standard and Complex track approval, unless waived
2. Standard and Complex spec approval, unless waived
3. Complex plan approval, unless waived
4. Observed verification evidence for every done claim, and a full suite that passes or fails only where the base commit does
5. Implementation matches the approved spec
6. Tech Lead approval before merging Complex work

Verification, spec compliance, and Complex Tech Lead approval cannot be waived. File count is only a warning signal: a mirrored low-risk change across several files can be Just Do It, while a one-line runtime, config, API, or deploy change cannot; the runtime or config one may be Light. The canonical gates and escalation list live in [fc-build-or-fix SKILL.md][bof], and the reviewer rules in [gates-and-dispatch.md][gates]; this section summarizes them.

Principles that hold on every track:

- **TDD**: no production code without an observed failing test first; docs use objective acceptance checks first.
- **Verify before claiming**: paste output; do not describe it.
- **Root cause first**: three failed fixes means rethink.
- **No guessing**: look up facts; ask about decisions.
- **YAGNI**: build only what was requested.
- **Cross-platform parity**: `install.sh` and `install.ps1` ship together.

## Verified facts, inferences, and unknowns

**Verified in the repository**

- Claude Code runs eleven skills, eleven reference files, and seven role prompts in Markdown, one session hook that prints a static JSON file, and three helper scripts. The other code is the two installers, the suite, the CI workflows, and the wiki publisher and checker.
- Role prompts and skills carry no `model` key, so the main agent runs the model the user chose. Agent frontmatter is committed: `name`, `description`, and on the six dispatched roles a `tools:` list plus `disallowedTools: Agent, Skill`; every authoring or review dispatch sets its model explicitly. *Cheaper workers* in [gates-and-dispatch.md][gates] is the one exception to the authoring default: it covers searches and low-risk Complex developer tasks, and never a review.
- Gates fail closed: unknown provenance leaves a gate unsatisfied, and standalone `/fc-review` or `/fc-second-opinion` runs are not gate substitutes.
- `/fc-review` dispatches at least one selector-chosen lens for every review, whatever the diff size; notes the main session writes itself are labeled same-session and never count as the independent review.
- The suite's rule-text checks prove a rule is present, not what it means; its header says so.
- Orchestration (`fc-pm.md` plus every `SKILL.md`) is capped at 600 lines, and the framework total at 1500 lines, a ratcheted line baseline, and a word cap.

**Inferred**

- Outside this repository, a request reaches the playbook only if Claude Code matches its description to a plain-language request. The repository states that intent but cannot enforce it.
- In Standard, the PM session writes the code itself: the build step names no developer; dispatches go to the survey, the brainstorm panel, the optional spec audit, and `fc-qa-code`.
- Claude Code and Copilot CLI load the plugin's `skills/` and `agents/` from their plugin caches.

**Unknown**

- Which agent type runs the blind second designer; `design-check.md` does not name one.
- Whether models follow these prompts: the suite checks prompt text and installers, not live runs.
- Whether the transcript fields stay accurate; `gate-provenance.md` calls them an internal, undocumented format.
- What `fc-pm` does if dispatched as a subagent anyway: the plugin registers it as `feature-crew:fc-pm`, while its description and prompt say it runs only as the main session.
- Whether Claude Code enforces `disallowedTools`: an open upstream report, [anthropics/claude-code#94202](https://github.com/anthropics/claude-code/issues/94202), says listed tools can still load, and Copilot CLI ignores the field; the `tools:` allowlist and the record check at each gate are the enforced controls.

## Where to start reading

1. [fc-build-or-fix SKILL.md][bof]: the control model in about 90 lines; the gate, dispatch, and QA rules it loads on demand are in [gates-and-dispatch.md][gates].
2. [run-discipline.md][run], [design-check.md][design], then [gate-provenance.md][prov].
3. [complex-track.md][complex]: the full pipeline.
4. [fc-qa-code.md][qacode] and [fc-developer.md][dev]: what dispatched roles receive and return.
5. [fc-ship SKILL.md][ship], then [ci-watch.sh][watch]: the merge path.
6. [install.sh][sh], then the top of [framework_test.sh][suite]: how the prompts ship, and what a passing suite does and does not prove.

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

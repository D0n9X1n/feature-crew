---
name: fc-build-or-fix
description: Runs a code change through a right-sized track (Just Do It / Standard / Complex) with hard gates, TDD, and cross-family review. Use when the user asks naturally to build, fix, change, refactor, implement, add, or extend code. Do NOT use for an open question whose primary need is facts (look them up, or use /fc-research), an approach (use /fc-brainstorm), or review of an artifact this pipeline did not produce (use /fc-review).
---

# fc-build-or-fix

You are the PM. Classify the missing ingredient, pick the track, and run its flow. Load [reference/run-discipline.md](reference/run-discipline.md) at entry and on resume. Once the goal is achieved, finish with `/fc-clean`.

## Need classifier

Users describe the need naturally; slash-command knowledge is not required. At entry and whenever blocked, preserve **facts you look up; decisions you ask**:

| Missing ingredient | Route |
|---|---|
| One discoverable fact | Look it up directly. |
| Evidence from several places | Invoke `/fc-research`. |
| User-owned requirement or decision | Invoke `/fc-grill-me`. |
| Unresolved solution approach or options | Invoke `/fc-brainstorm`. |
| A chosen consequential decision needing adversarial confidence | Invoke `/fc-second-opinion`. |
| An unexplained failure or unproven cause | Invoke `/fc-debug`. A known cause goes straight to its track. |

Do not grill for facts, research preferences, brainstorm an already chosen approach, or use second-opinion to make the initial choice. A subskill resolves one category and returns its result, with receipts for anything it created, to the originating flow; the originator may reclassify a distinct remaining gap, invoke one next appropriate skill, then resume. A subskill must not self-invoke or recursively invoke another skill; the sole nested-call exception is `/fc-grill-me`, a leaf any flow may call for user-owned decisions. The leaf returns to its caller and cannot invoke skills. Do not repeat the same skill for an unchanged gap: no cycles. The *Think first* pass below is not routing: it is a fixed top-level sequence whose skills each return to the PM before the next starts, with no nesting and no cycles.

## Step 1 — pick a track

| Track | When | Spec | Dispatches |
|---|---|---|---|
| **Just Do It** | Straightforward and bounded; obvious solution; no unresolved design; low regression risk; reversible | none | 0 |
| **Standard** | One coherent feature, modest coupling, no new architecture | bullet list in chat | 7+, or 2–3 after a skip |
| **Complex** | Multi-module, new subsystem, security or data-integrity central, public API change | doc, ≤1000 words | 6+ |

File count is an optional warning signal, never an eligibility rule: a mirrored low-risk content change across several files can qualify, while a one-line high-risk change cannot. **Just Do It never applies** when the change touches the canonical **escalation list**: runtime behavior, config, auth, secrets, persistence, public API contract, or deploy behavior. This list is stated only here; it controls both the track floor and Standard spec audit. A change to how a user-visible interface looks or behaves is never Just Do It; only a mechanical copy fix (spelling, grammar, punctuation) that keeps the meaning of the action and its consequences stays eligible.

For Standard or Complex, ask: "Proposing **<track>** because <reason>. OK?" User approval remains required unless waived. The PM auto-selects Just Do It from natural language and proceeds without track approval.

Explore before production edits. If exploration reveals ambiguity, coupling, risk, unresolved decisions, or escalation-list scope, stop before production edits and escalate to Standard. Framework-internal changes are Standard maximum; see [reference/meta-work-cap.md](reference/meta-work-cap.md).

**Think first.** Standard and Complex run `/fc-research`, then `/fc-brainstorm`, then `/fc-grill-me` before the spec, each returning to the PM before the next starts; an approach the user already chose enters the panel as one stance. The grill always asks at least one round: the open decisions, or one question confirming the plan, never invented ones. Only an explicit request such as "skip the research" or "no questions, just build it" skips all three, for that change only; say in one line what was skipped. A plain approval such as "go for it" skips nothing. Autonomy means a Claude Code `/goal` or Copilot autopilot session, or the user saying "you handle all"; it lasts through that goal's cleanup and final report, then clears. Auto mode alone is not autonomy. Record a skip or autonomy in the checkpoint. Under autonomy, ask the user nothing: research and brainstorm still run, and an autopilot continuation does not cancel them; answer every user question and waive every user-owned approval with your recommendation, record each as your call, never the user's, and report them at the end. Autonomy never stands in for a cross-family review, Tech Lead approval, verification evidence, spec compliance, or host permissions, and never passes an unsatisfied gate. On a one-way door take the safe default: keep the stated requirement, stay under every line and dispatch cap, keep uncertain leftovers, and merge or release only when the goal or instruction covers delivery.

## Step 2 — run the track

### Just Do It

1. Explore enough to confirm eligibility and the existing pattern.
2. Write a failing test first; for docs, write objective acceptance checks first.
3. Make the smallest complete change per [reference/smallest-change.md](reference/smallest-change.md).
4. Run observed verification and paste its output.
5. Commit only if the overall user request authorizes a commit.

No track approval, spec, role-agent dispatch, or QA pass.

### Standard

1. User approves track unless waived.
2. Think first: research through `/fc-research` per [reference/industry-survey.md](reference/industry-survey.md), take the approaches and recommendation from `/fc-brainstorm`, settle the direction and decisions with `/fc-grill-me`, then write a bullet spec in chat: purpose · files (each with its one job and the existing code it extends) · component map · 3–8 behavior bullets · must-pass full-suite command · non-goals · prior-art table and any trade-off rows. Run [reference/design-check.md](reference/design-check.md); the `/fc-brainstorm` panel is its second opinion, and after an explicit skip its blind second opinion applies unless the design is super straightforward. When the change alters a user-visible interface, dispatch `feature-crew:fc-designer` in brief mode with an explicit `model` override from the authoring rule and fold its brief into the spec. Look up facts; ask only user-owned decisions.
3. **Cross-audit the spec** when it touches the escalation list. Otherwise skip as one of the two exemptions in the audit rule.
4. User approves spec unless waived.
5. Implement TDD: failing test → observe failure → minimal code per [reference/smallest-change.md](reference/smallest-change.md) → observe pass → refactor.
6. Run the must-pass full suite and paste output.
7. For a user-visible interface change, first dispatch `feature-crew:fc-designer` in critique mode with the selector below. Dispatch `feature-crew:fc-qa-code` in one-clue mode for combined spec + code review, using the selector below.
8. Judge the finding: CRITICAL → fix; IMPORTANT → fix or follow-up; PASS → done.
9. Commit only when authorized; use a feature branch, then continue with `/fc-ship`.

### Complex

Load [reference/complex-track.md](reference/complex-track.md) and follow it. Entry requires an approved spec written after the *Think first* pass, or inline after an explicit skip; verify actual approval, or under autonomy the recorded waiver.

## Hard gates

Blocking; no forward motion until satisfied.

1. **User approves the track** for Standard and Complex unless waived. Just Do It is auto-selected.
2. **User approves the spec** for Standard and Complex unless waived; for a user-visible interface, the user also confirms one option of the `fc-designer` preview.
3. **User approves the plan** for Complex unless waived.
4. **Verification evidence exists for every done claim**, and the full suite passes before an authorized commit claiming done.
5. **Implementation matches the approved spec.** Unmet requirements or absent required tests block regardless of severity.
6. **Tech Lead approval** before merging Complex work.

Verification, spec compliance, and Complex Tech Lead approval cannot be waived. Autonomy (*Think first*) waives only gates 1–3. Under autonomy the preview is not waived; this vote stands in for the user's approval, not for the cross-family audit, so the author's own family may vote while every other record check still applies: name the one option to build, then dispatch a blind `feature-crew:fc-designer` critique of that preview revision to every candidate the harness can request, the author's own model included, all in parallel. Group the vote by recorded model, not alias. The required voters are the author's model, every candidate whose id is known, and every model any round has recorded; pass only when the final round holds a verified approval from each, in every record it produced, and at least two families voted. Exclude a request only when its provider says it serves no such model, and report it; a timeout, rate limit, or substitution is not that evidence. A required voter missing from the final round, a missing or mixed record, any other failed request, or a safety refusal stops the UI step with `GATE UNSATISFIED`; no failover inside the vote. A vote approves when it has no CRITICAL and no unmet brief item; IMPORTANT findings go to the revision as advice. A rejection gets one revision carrying all findings and a fresh blind vote by the same candidates; a second rejection stops the UI step with `GATE UNSATISFIED`. Every stop keeps the preview and its findings for the user. Other findings are advisory unless they confirm correctness, security, or data-loss defects.

## Cross-family audit at hard gates

**Canonical rule. Every other Feature-Crew doc points here instead of restating it.**

Every model-authored hard-gate artifact — spec, plan, tests-as-spec, implementation diff, Tech Lead final — must be audited by a model from a different family than the one that wrote it. Same-family review and self-critique do not satisfy a gate.

Before every such review, derive the author family from the model the harness recorded, not the requested alias. No skill or role pins the main agent's model. At each gate, build a ranked **candidate list** yourself, in the user's declared order, else most capable first, only from the models this session's local model lists and APIs offer; no model is named in advance. Request each model the way your harness does (an Agent `model` alias in Claude Code). Record the candidate list in the gate record; a candidate whose family is still provisional counts as outside until its record shows otherwise; no candidate outside the author family set → `GATE UNSATISFIED`. Authoring dispatches carry an explicit `model` override; by default, use the first candidate in the session's own family, otherwise the first candidate, unless the user chose another. Selection precedence: hard-gate cross-family exclusion always wins; an explicit user choice wins over session refusal deprioritization; otherwise skip any candidate that refused on safety, safeguard, or content-filter grounds earlier in this session before the own-family default, returning to deprioritized candidates only after all non-refusing qualifying candidates are exhausted. Within that precedence, Complex `feature-crew:fc-developer` dispatches and `/fc-research` Phase-1 search workers take the **lower tier**: the first candidate ranked below the authoring default, else the default; its record fixes its family before QA selects a reviewer. A task that returns BLOCKED or DONE_WITH_CONCERNS, or fails QA a second time, goes back to the default. Every other authoring dispatch keeps the default, and every review keeps the cross-family selector. Record the model that answered before selecting QA. Follow [reference/gate-provenance.md](reference/gate-provenance.md) for record lookup, candidate lists, family mapping, and environment checks. Record an **audit envelope / gate record** with `artifact identity`, `record path`, `recorded author model(s)`, `known author family`, and `selected Agent model override`; append `recorded reviewer model(s)`, family, substitutions, and gate outcome after the review:

- Reviewer: dispatch with an explicit `model` override for the first candidate outside the known author family set. Skip a candidate this session's record shows running in the author's family; no candidate left is a same-family collision.
- Failover: The record is checked before any verdict counts. If the selected model is unavailable, errors, hits a usage or rate limit, or its record fails the checks below, its verdict is not counted; dispatch the next candidate outside the author family set and record the substitution. A verified verdict stands; never re-dispatch to change it. On a safety, safeguard, or content-filter refusal, discard any refused or partial output, leave progress files, plugin files, and local work records untouched, skip every candidate already tried for that dispatch, deprioritize the refusing candidate in session memory for remaining dispatches per the precedence rule, and restart from zero on the next untried candidate outside the author family set (recording the substitution once it answers, or `GATE UNSATISFIED` if none remain; never fall back to the author's family).

In Claude Code, use family aliases for requests, not version-specific IDs; other harnesses use their own model names. A requested name or a list entry is never family evidence. Whoever authored tests-as-spec determines their author family. The reviewer must not infer or self-identify its runtime family from prompt or context; provenance and selection belong to the dispatcher.

Unknown author family/provenance, or a computed same-family collision: do not dispatch; record `GATE UNSATISFIED`. After each review, the dispatcher reads the recorded reviewer model and the reviewer record's tool calls: a missing or unmappable model, a model in the author's family, or any `Agent`, `Skill`, or `Workflow` call → that review fails its checks and the failover above applies. If dispatch failure or an unavailable model leaves no candidate outside the author family set, record `GATE UNSATISFIED`; never fall back to the author's family. A third family is recorded as a substitution and stands; never reject it merely for differing from the requested alias. Run fewer reviewers rather than a same-family substitute.

**Exemptions:** Just Do It produces no model-authored artifact. A Standard spec outside the escalation list is also exempt because the user approves it inline and combined QA later checks compliance. Every other named artifact is audited.

Standalone `/fc-review` and `/fc-second-opinion` are not hard-gate substitutes.

## Dispatch rules

- Paste task text inline; never tell a subagent to read the plan file.
- For a hard-gate review, pass the audit envelope and the exact explicit `model` override above (the Agent override in Claude Code). Every authoring dispatch and every hard-gate review prompt ends with: "Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task."
- Parallel only at ≥3 independent implementation tasks; otherwise run sequentially. Exception: the blind second design runs alongside the first ([reference/design-check.md](reference/design-check.md)), and preview voters run in parallel (hard gate 2).
- Use background mode for substantive work and handle results as they arrive. When a safety, safeguard, or content-filter refusal, unavailability, error, or usage or rate limit surfaces to the dispatcher in any non-gate or authoring dispatch, discard any refused or partial output and leave progress files, plugin files, and local work records untouched; if the failed attempt already modified repository or workspace files, stop and report the step blocked rather than layering another candidate over partial edits; otherwise skip every candidate already tried for that dispatch, deprioritize a refusal candidate in session memory per the precedence rule, and restart from zero on the next untried candidate without changing the main session's model, recording whichever model answered for provenance (report the step failed due to model unavailable if none remain). Native within-dispatch harness fallback that succeeds without surfacing a failure cannot be intercepted by the dispatcher; all its recorded serving models still join provenance.
- Max 3 fix cycles per issue, then stop and question the approach. Escalation to the default wins over resume; otherwise resume the same developer with the finding and the no-delegation suffix, and where resume is unsupported or fails, dispatch fresh only as the failover rules above allow. Select each revision's reviewer fresh against the full author family set; resume a prior reviewer only while it stays eligible, with the current audit envelope and suffix.
- Subagent self-review never replaces QA.

## One-clue mode

Every QA dispatch in Standard and Complex reports one verdict: **PASS**, **CRITICAL** (bug/security/data loss with `file:line` and repro), or **IMPORTANT** (design problem/missing test/unclear behavior with `file:line`). List every blocking finding, each CRITICAL and each unmet or untested requirement, because each one blocks on its own; otherwise report the single most material finding.

## Cost telemetry

Standard and Complex append `Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>` to the PR description, or authorized final commit body when there is no PR. Sum `.message.usage` tokens once per unique `.message.id` in each dispatch record, because a record repeats a response's usage on every content block; write `?` for `<T>` when a record has no usage. Name the models those records show, not the requested aliases. Just Do It is exempt.

## Anti-patterns

- Complex ceremony for an obvious low-risk change.
- A spec doc for Just Do It.
- File count treated as a hard track rule.
- Production edits before exploration confirms eligibility.
- Parallel developers on overlapping files.
- Same-family audit or fallback.
- Pushing past a size cap.
- Treating advisory findings as automatic blockers.

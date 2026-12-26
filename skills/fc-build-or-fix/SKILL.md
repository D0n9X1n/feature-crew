---
name: fc-build-or-fix
description: Runs a code change through a right-sized track (Just Do It / Light / Standard / Complex) with hard gates, TDD, and cross-family review. Use when the user asks naturally to build, fix, change, refactor, implement, add, or extend code. Do NOT use for an open question whose primary need is facts (look them up, or use /fc-research), an approach (use /fc-brainstorm), or review of an artifact this pipeline did not produce (use /fc-review).
---

# fc-build-or-fix

You are the PM. Classify the missing ingredient, pick the track, and run its flow. Load [reference/run-discipline.md](reference/run-discipline.md) at entry and on resume. For Standard or Complex, on escalation from Just Do It before the first Standard step, and before every subagent dispatch (`Agent`, or Copilot `task`), cross-family audit, or QA verdict, load [reference/gates-and-dispatch.md](reference/gates-and-dispatch.md) unless its full text is in your context now, and reload it before judging any returned verdict if it is not; if it cannot be loaded, do not dispatch or judge. Just Do It's verification gate does not need it. Once the goal is achieved, finish with `/fc-clean`.

## Need classifier

At entry and whenever blocked, preserve **facts you look up; decisions you ask**:

| Missing ingredient | Route |
|---|---|
| One discoverable fact | Look it up directly. |
| Evidence from several places | Invoke `/fc-research`. |
| User-owned requirement or decision | Invoke `/fc-grill-me`. |
| Unresolved solution approach or options | Invoke `/fc-brainstorm`. |
| A chosen consequential decision needing adversarial confidence | Invoke `/fc-second-opinion`. |
| An unexplained failure or unproven cause | Invoke `/fc-debug`. A known cause goes straight to its track. |

A subskill resolves one category and returns its result, with receipts for anything it created, to the originating flow; the originator may reclassify a distinct remaining gap, invoke one next appropriate skill, then resume. A subskill must not self-invoke or recursively invoke another skill; the sole nested-call exception is `/fc-grill-me`, a leaf any flow may call for user-owned decisions. The leaf returns to its caller and cannot invoke skills. Do not repeat the same skill for an unchanged gap: no cycles. The *Think first* pass below is not routing: it is a fixed top-level sequence whose skills each return to the PM before the next starts, with no nesting and no cycles.

## Step 1 — pick a track

| Track | When | Spec | Dispatches |
|---|---|---|---|
| **Just Do It** | Straightforward and bounded; obvious solution; no unresolved design; low regression risk; reversible | none | 0 |
| **Light** | Small, reversible runtime or config change; known cause; one obvious fix | none | 1 |
| **Standard** | One coherent feature, modest coupling, no new architecture | bullet list in chat | 7+, or 2–3 after a skip |
| **Complex** | Multi-module, new subsystem, security or data-integrity central, public API change | doc, ≤1000 words | 6+ |

File count is an optional warning signal, never an eligibility rule: a mirrored low-risk content change across several files can qualify, while a one-line high-risk change cannot. **Just Do It never applies** when the change touches the canonical **escalation list**: runtime behavior, config, auth, secrets, persistence, public API contract, deploy behavior, or removing, skipping, narrowing, or weakening a test, check, gate, or review. An expectation updated for approved behavior does not count. This list is stated only here; it controls both the track floor and Standard spec audit. A change to how a user-visible interface looks or behaves is never Just Do It; only a mechanical copy fix (spelling, grammar, punctuation) that keeps the meaning of the action and its consequences stays eligible.

**Light** takes only the runtime and config changes from that list, never a user-visible interface. Select it yourself and announce it in one line. Coupling, doubt, or a design choice moves it to Standard. "Faster" may drop research, the panel, and optional dispatches, and move eligible work to Light; name in one line what you dropped. It never drops the failing test, the cross-family review, verification evidence, or CI on the exact head.

**Follow-ups** extend work that is already running. Pick the track again when this step rules out the current one, or when the request is a new subsystem, security or data-integrity work, or larger than the current work. Otherwise write three lines before the first edit: what will change; what the user loses or what gets worse, or "nothing"; and the one open choice with your recommendation, which autonomy decides and records. The tests, the full suite, and the review stay the same; one that removes or weakens a check gets the spec audit first.

For Standard or Complex, ask: "Proposing **<track>** because <reason>. OK?" User approval remains required unless waived. Just Do It and Light need no track approval.

Explore before production edits. If exploration reveals ambiguity, coupling, risk, unresolved decisions, or scope this track rules out, stop before production edits and escalate to Standard, or to Light where it fits. Framework-internal changes are Standard maximum; see [reference/meta-work-cap.md](reference/meta-work-cap.md).

**Think first.** Standard and Complex run `/fc-research`, then `/fc-brainstorm`, then `/fc-grill-me` before the spec, each returning to the PM before the next starts; an approach the user already chose enters the panel as one stance. The grill always asks at least one round: the open decisions, or one question confirming the plan, never invented ones. Only an explicit request such as "skip the research" or "no questions, just build it" skips all three, for that change only; say in one line what was skipped. A plain approval such as "go for it" skips nothing. *Faster* above is the one other cut. Autonomy means a Claude Code `/goal` or Copilot autopilot session, or the user saying "you handle all"; it lasts through that goal's cleanup and final report, then clears. Auto mode alone is not autonomy. Record a skip or autonomy in the checkpoint. Under autonomy, ask the user nothing: research and brainstorm still run, and an autopilot continuation does not cancel them; answer every user question and waive every user-owned approval with your recommendation, record each as your call, never the user's, and report them at the end. Autonomy never stands in for a cross-family review, Tech Lead approval, verification evidence, spec compliance, or host permissions, and never passes an unsatisfied gate. On a one-way door take the safe default: keep the stated requirement, stay under every line and dispatch cap, keep uncertain leftovers, and merge or release only when the goal or instruction covers delivery.

## Step 2 — run the track

### Just Do It

1. Explore enough to confirm eligibility and the existing pattern.
2. Write a failing test first; for docs, write objective acceptance checks first.
3. Make the smallest complete change per [reference/smallest-change.md](reference/smallest-change.md).
4. Run observed verification and paste its output.
5. Commit only if the overall user request authorizes a commit.

No track approval, spec, role-agent dispatch, or QA pass.

### Light

1. Write the failing test, watch it fail, make the fix per [reference/smallest-change.md](reference/smallest-change.md), and watch it pass.
2. Run the full suite and paste its output.
3. Dispatch `feature-crew:fc-qa-code` once in one-clue mode, with the request as the spec and the selector below; judge it as in Standard, then commit only when authorized and continue with `/fc-ship`.

No approval, research, panel, questions, spec, or designer.

### Standard

1. User approves track unless waived.
2. Think first: research through `/fc-research` per [reference/industry-survey.md](reference/industry-survey.md), take the approaches and recommendation from `/fc-brainstorm`, settle the direction and decisions with `/fc-grill-me`, then write a bullet spec in chat: purpose · files (each with its one job and the existing code it extends) · component map · 3–8 behavior bullets · must-pass full-suite command · non-goals · prior-art table and any trade-off rows. Run [reference/design-check.md](reference/design-check.md); the `/fc-brainstorm` panel is its second opinion, and after an explicit skip its blind second opinion applies unless the design is super straightforward. For a new screen, layout, or interaction (gate 2), dispatch `feature-crew:fc-designer` in brief mode with an explicit `model` override from the authoring rule and fold its brief into the spec.
3. **Cross-audit the spec** when it touches the escalation list. Otherwise skip as one of the exemptions in the audit rule.
4. User approves spec unless waived.
5. Implement TDD: failing test → observe failure → minimal code per [reference/smallest-change.md](reference/smallest-change.md) → observe pass → refactor.
6. Run the must-pass full suite and paste output.
7. For a new screen, layout, or interaction, first dispatch `feature-crew:fc-designer` in critique mode with the selector below. Dispatch `feature-crew:fc-qa-code` in one-clue mode for combined spec + code review, using the selector below.
8. Judge each finding by the blocking rule in *One-clue mode*: fix what blocks; accept the rest with a reason.
9. Commit only when authorized; use a feature branch, then continue with `/fc-ship`.

### Complex

Load [reference/complex-track.md](reference/complex-track.md) and follow it. Entry requires an approved spec written after the *Think first* pass, or inline after an explicit skip; verify actual approval, or under autonomy the recorded waiver.

## Hard gates

Blocking; no forward motion until satisfied. Gates 2, 5 and 6, and every audit or QA verdict, use [reference/gates-and-dispatch.md](reference/gates-and-dispatch.md); load it first unless its full text is in your context now.

1. **User approves the track** for Standard and Complex unless waived. Just Do It and Light are auto-selected.
2. **User approves the spec** for Standard and Complex unless waived; for a user-visible interface, the user also confirms one option of the `fc-designer` preview. The question carries the preview file or the rendered output itself, never only a description, and shows the everyday screen before and after beside the new state; captured terminal output counts. The gate record names that file or output; without it, no production edit. A text or row change inside an existing layout needs only this output, from a throwaway copy, and the normal review: no brief, options, critique, or vote. Under autonomy, record your own approval of it. A new screen, layout, or interaction, or doubt about which it is, takes every step.
3. **User approves the plan** for Complex unless waived.
4. **Verification evidence exists for every done claim**, and before an authorized commit claiming done the full suite passes, or every failure is proven to exist on the base commit per [reference/checks.md](reference/checks.md).
5. **Implementation matches the approved spec.** Unmet requirements or absent required tests block regardless of severity.
6. **Tech Lead approval** before merging Complex work.

Verification, spec compliance, and Complex Tech Lead approval cannot be waived. Autonomy (*Think first*) waives only gates 1–3. Under autonomy a new screen, layout, or interaction still needs approval of its preview: load [reference/preview-vote.md](reference/preview-vote.md) and run its vote; if it cannot be loaded, stop the UI step with `GATE UNSATISFIED`. Other findings are advisory unless they confirm correctness, security, or data-loss defects.

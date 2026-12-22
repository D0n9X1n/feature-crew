# Complex track

Loaded on demand by `/fc-build-or-fix`. Multi-module work, new subsystems, security or data-integrity central, public API changes.

## Flow

Every model-authored review below uses the canonical artifact-author selector in `/fc-build-or-fix`: read the recorded author model, record the audit envelope, call Agent with its exact selected `model` override, then verify the recorded reviewer model before accepting the audit. Pin authoring calls too; see [gate-provenance.md](gate-provenance.md). Missing author evidence leaves the gate unsatisfied; a reviewer with missing evidence or a family collision fails over to the next candidate, and the gate is unsatisfied when none is left.

1. **User approves track.**
2. **Spec.** Survey first per [industry-survey.md](industry-survey.md); its evidence goes into the spec and, unchanged, to the architect and the blind second designer. Then take the approaches from `/fc-brainstorm`, settle decisions with `/fc-grill-me`, and write the spec (*Think first* in `/fc-build-or-fix`). When the change alters a user-visible interface, fold a `feature-crew:fc-designer` brief into the spec; write it inline without them only after an explicit skip. Path: `docs/specs/YYYY-MM-DD-<topic>-design.md`. Hard cap **1000 words** — over the cap, decompose into sub-projects, each with its own spec → plan cycle.
3. **Cross-audit the spec.** Dispatch with the selected override in one-clue mode. Focus on must-pass criteria and test strategy. Address CRITICAL findings before asking for approval.
4. **User approves the spec.** Hard gate. Verify this happened — a spec file on disk is not approval. Under autonomy, the recorded waiver (*Think first* in `/fc-build-or-fix`) is the evidence. For a user-visible interface, the user's confirmed preview option is needed too, or under autonomy the recorded preview vote (hard gate 2).
5. **Architect.** Dispatch `feature-crew:fc-architect` with an explicit `model` override from the authoring rule in `/fc-build-or-fix`, the full spec text inline, plus project structure and tech constraints. Record its actual author model before plan QA. Plan cap **500 lines**. Over the cap, the architect decomposes; if irreducible, escalate to the user for re-scoping. In parallel, dispatch the blind second designer per [design-check.md](design-check.md), then resume the architect with its sketch to compare and reconcile in the plan.
6. **Cross-audit the plan.** Dispatch with the selected override in one-clue mode. Focus on tasks that trace to no requirement, requirements with no task, components that duplicate existing code or fail the fitness check, placeholders, and naming drift. Address CRITICAL findings before approval.
7. **User approves the plan.** Hard gate. Under autonomy, the recorded waiver is the evidence.
8. **Implementation.** Group tasks by file independence. Dispatch `feature-crew:fc-developer` with an explicit `model` override from the authoring rule in `/fc-build-or-fix`, or the cheaper developer that [*Cheaper workers*](gates-and-dispatch.md) allows, in parallel only at ≥3 genuinely independent tasks; 1–2 run sequentially. Paste each task's full text inline, with [smallest-change.md](smallest-change.md), and record the actual author models for tests-as-spec and implementation before QA.
9. **Per-task QA.** Select and record an explicit override for the tests-as-spec author before `feature-crew:fc-qa-spec`, and for the implementation author before `feature-crew:fc-qa-code`. In Complex, `feature-crew:fc-qa-code` skips spec compliance. For a user-visible interface, also select an override for the implementation author before `feature-crew:fc-designer` in critique mode.
10. **Tech Lead final.** Select and record the override, then dispatch `feature-crew:fc-tech-lead` with spec, plan, full diff, and task summaries. Hard gate before merge.
11. **Cost telemetry.** Append the `Cost:` line defined in `/fc-build-or-fix` to the PR description.

## Worked example

> "Build OAuth + SAML auth." (Illustrative. Families A and B stand for whatever the candidate list holds; the records decide the families.)
>
> PM proposes Complex in a family-A session. `/fc-brainstorm` returns a chosen approach; `/fc-grill-me` returns settled provider/session/RBAC decisions. Spec written, 850 words. The harness records a family-A author, so the selector requests the first family-B candidate, which hits a rate limit, so the next candidate outside family A reviews it and the substitution is recorded. The audit flags a missing logout criterion → addressed → user approves.
>
> `fc-architect`, requested as the session family's first candidate under the authoring rule, returns a 380-line plan, 12 tasks. Its recorded model is family A, so the selector requests the first family-B candidate; the recorded reviewer is family B. The audit passes → user approves. These families are observed, not inferred from aliases; a substituted same-family reviewer's verdict would not count, and the next candidate outside family A would review instead.
>
> 4 tasks are independent (DB schema, OAuth config, SAML config, login shell) → parallel. 8 are sequenced. Developers requested as the session family's first candidate under the authoring rule record as family A; each QA and final dispatch records artifact identity, recorded author model, author family, and selected override first, then checks the recorded reviewer model.
>
> Per-task QA catches a CRITICAL: session token not invalidated on logout. Fixed in one dev cycle. `fc-tech-lead` approves. PR opened.
>
> `Cost: 18 dispatches, ~30M dispatch tokens, ~3h wall-clock, models: <family A> + <family B> (recorded)`

## Failure modes

- **Plan over 500 lines** → decompose. Never ship an oversized plan "because the feature is big."
- **Parallel devs on shared files** → merge conflicts and duplicated work. Group by file independence, not by task count.
- **Spec approval assumed** → the most common gate leak. A spec doc existing is not a user approving it.
- **Plan shipped unaudited** → the rule names `plan` as a must-audit artifact, and it is the easiest one to skip because the architect's output reads as authoritative.
- **QA findings batched to the end** → fix loops stack. QA each task as its developer finishes.

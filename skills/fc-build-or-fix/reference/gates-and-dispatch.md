# Gates and dispatch

Loaded by `/fc-build-or-fix` for Standard and Complex, and by every flow before a dispatch, audit, or QA verdict; Just Do It never needs it. It is the canonical home of the cross-family selector.

## Cheaper workers

The one exception to the authoring default below. An explicit user choice wins, and a refusal, error, or limit follows *Dispatch rules*.

- **Search helpers** only find and quote: send no `model` when the host documents a cheaper default for its search agent (Copilot `explore`); otherwise request the cheapest listed candidate able to read and cite (Claude Code's `Explore` inherits the session's model). If the price order is unknown, send none. The caller rechecks at the source every claim its decision rests on. Rerun an unusable result once at the authoring default; the rerun counts toward the caller's dispatch cap, and with no slot left the gap is reported.
- **Developers**, Complex only: a cheaper candidate from the session vendor's own list is allowed only when the approved plan names the exact files, tests, and expected results, and the task touches no security, data, migration, public API, concurrency, or prompt text. The default author wrote the task, so its family joins the developer's recorded family in the author family set, and review stays with the reviewer it would have had. Never request a developer from the family that review would use; it would push review to a third, uncached family.
- **Back up:** An ambiguity, a blocked task, an edit outside the named files, a weakened test, or any CRITICAL sends the next cycle to the default author, and every contributing model stays in the author set. Otherwise a fix cycle resumes the same developer instead of starting cold.

Specs, plans, synthesis, panels, preview votes, and every review keep the default rules.

## Cross-family audit at hard gates

**Canonical rule. Every other Feature-Crew doc points here instead of restating it.**

Every model-authored hard-gate artifact — spec, plan, tests-as-spec, implementation diff, Tech Lead final — must be audited by a model from a different family than the one that wrote it. Same-family review and self-critique do not satisfy a gate.

Before every such review, derive the author family from the model the harness recorded, not the requested alias. No skill or role pins the main agent's model. At each gate, build a ranked **candidate list** yourself, in the user's declared order, else most capable first, only from the models this session's local model lists and APIs offer; no model is named in advance. Request each model the way your harness does (an Agent `model` alias in Claude Code). Record the candidate list in the gate record; a candidate whose family is still provisional counts as outside until its record shows otherwise; no candidate outside the author family set → `GATE UNSATISFIED`. Authoring dispatches carry an explicit `model` override; by default, use the first candidate in the session's own family, otherwise the first candidate, unless the user chose another. Selection precedence: hard-gate cross-family exclusion always wins; an explicit user choice wins over session refusal deprioritization; otherwise skip any candidate that refused on safety, safeguard, or content-filter grounds earlier in this session before the own-family default, returning to deprioritized candidates only after all non-refusing qualifying candidates are exhausted. Record the model that answered before selecting QA. Follow [reference/gate-provenance.md](gate-provenance.md) for record lookup, candidate lists, family mapping, and environment checks. Record an **audit envelope / gate record** with `artifact identity`, `record path`, `recorded author model(s)`, `known author family`, and `selected Agent model override`; append `recorded reviewer model(s)`, family, substitutions, and gate outcome after the review:

- Reviewer: dispatch with an explicit `model` override for the first candidate outside the known author family set. Skip a candidate this session's record shows running in the author's family; no candidate left is a same-family collision.
- Failover: The record is checked before any verdict counts. If the selected model is unavailable, errors, hits a usage or rate limit, or its record fails the checks below, its verdict is not counted; dispatch the next candidate outside the author family set and record the substitution. A verified verdict stands; never re-dispatch to change it. On a safety, safeguard, or content-filter refusal, discard any refused or partial output, leave progress files, plugin files, and local work records untouched, skip every candidate already tried for that dispatch, deprioritize the refusing candidate in session memory for remaining dispatches per the precedence rule, and restart from zero on the next untried candidate outside the author family set (recording the substitution once it answers, or `GATE UNSATISFIED` if none remain; never fall back to the author's family).

In Claude Code, use family aliases for requests, not version-specific IDs; other harnesses use their own model names. A requested name or a list entry is never family evidence. Whoever authored tests-as-spec determines their author family. The reviewer must not infer or self-identify its runtime family from prompt or context; provenance and selection belong to the dispatcher.

Unknown author family/provenance, or a computed same-family collision: do not dispatch; record `GATE UNSATISFIED`. No verdict counts before [verify-review.sh](../../../scripts/verify-review.sh) prints `PASS` for it against every author family (`--vote` for a preview vote). The script reads the recorded reviewer model and the reviewer record's tool calls: a missing or unmappable model, a model in the author's family, an unfinished or unreadable record, or any `Agent`, `Skill`, or `Workflow` call → that review fails its checks and the failover above applies. If dispatch failure or an unavailable model leaves no candidate outside the author family set, record `GATE UNSATISFIED`; never fall back to the author's family. A third family is recorded as a substitution and stands; never reject it merely for differing from the requested alias.

**Removed or weakened checks.** A spec, or a later change to it such as a follow-up, that removes or weakens a check lists each one and what still covers it. The auditor verifies that list in the code before the edit, on every track.

**Exemptions:** Just Do It produces no model-authored artifact. Light has no spec; its diff is audited. A Standard spec outside the escalation list is also exempt because the user approves it inline and combined QA later checks compliance. Every other named artifact is audited.

Standalone `/fc-review` and `/fc-second-opinion` are not hard-gate substitutes.

## Dispatch rules

- Paste task text inline; never tell a subagent to read the plan file.
- For a hard-gate review, pass the audit envelope and the exact explicit `model` override above (the Agent override in Claude Code). Every authoring dispatch and every hard-gate review prompt ends with: "Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task."
- Parallel only at ≥3 independent implementation tasks; otherwise run sequentially. Exception: the blind second design runs alongside the first ([reference/design-check.md](design-check.md)), and preview voters run in parallel (hard gate 2).
- Use background mode for substantive work and handle results as they arrive. When a safety, safeguard, or content-filter refusal, unavailability, error, or usage or rate limit surfaces to the dispatcher in any non-gate or authoring dispatch, discard any refused or partial output and leave progress files, plugin files, and local work records untouched; if the failed attempt already modified repository or workspace files, stop and report the step blocked rather than layering another candidate over partial edits; otherwise skip every candidate already tried for that dispatch, deprioritize a refusal candidate in session memory per the precedence rule, and restart from zero on the next untried candidate without changing the main session's model, recording whichever model answered for provenance (report the step failed due to model unavailable if none remain). Native within-dispatch harness fallback that succeeds without surfacing a failure cannot be intercepted by the dispatcher; all its recorded serving models still join provenance.
- Name a scratch folder of its own in every dispatch; the agent may delete only inside it. Check any dispatch that has been silent for 10 minutes.
- Subagent self-review never replaces QA.

## One-clue mode

Every QA dispatch reports one verdict: **PASS**, **CRITICAL** (it blocks: `file:line` and repro), or **IMPORTANT** (worth fixing, does not block: `file:line`). List every blocking finding, each CRITICAL and each unmet or untested requirement, because each one blocks on its own; otherwise report the single most material finding.

A finding blocks when a normal user on a supported setup would meet it, or when it is a security or data-loss problem or an unmet or untested requirement. The dispatcher may accept any other finding with one line of reason in the gate record and the PR. A later round gets the accepted list and only the new diff. The third round is the last: a finding that still blocks stops the work and goes to the user, and never passes.

## Cost telemetry

Standard and Complex append `Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>` to the PR description with [cost-report.sh](../../../scripts/cost-report.sh): `--pr <number> <session record>`, or `--line <session record>` for an authorized final commit body when there is no PR. What it cannot read becomes `?`; a missing cost never blocks. Just Do It and Light are exempt.

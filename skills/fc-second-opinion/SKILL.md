---
name: fc-second-opinion
description: Adversarially stress-tests a claim, decision, or conclusion by trying to refute it from several angles and returning a verdict. Use when the user is about to commit to something and wants it attacked first — "am I right that", "talk me out of", "is this the right call". Do NOT use for reviewing a concrete artifact like a diff or spec (use /fc-review), and do NOT use it to satisfy a Feature-Crew hard gate — gate audits run inside /fc-build-or-fix.
disallowed-tools: Write Edit NotebookEdit
---

# fc-second-opinion

Attacks a position: the burden of proof is on the claim. Before every dispatch (`Agent`, or Copilot `task`) or verdict here, load [gates-and-dispatch.md](../fc-build-or-fix/reference/gates-and-dispatch.md) unless its full text is in your context now; if it cannot be loaded, do not dispatch or judge.

Read-only by policy: do not edit files or mutate repository state through any tool, including shell commands or refuters. Frontmatter removes `Write`, `Edit`, and `NotebookEdit` only for the turn that loads the skill. Bash and PowerShell remain write-capable when available; the confirmation reply clears those frontmatter settings, not this policy. Reapply the policy after replies and include it in every refuter prompt; never rely on the loading turn's model for later dispatches.

**This is not a substitute for a hard gate.** It is opt-in; the audits inside `/fc-build-or-fix` stay mandatory.

## 1 — State the claim

Write the claim as one falsifiable sentence, and confirm it with the user before spending dispatches. Say "Postgres is the right store because we need concurrent writers within 6 months", not "Postgres over SQLite".

## 2 — Steelman

Before any criticism, state the strongest honest case **for** the claim. Use the version its best advocate would recognize.

## 3 — Refute

Dispatch **2–3 subagents**, each with a distinct lens (correctness · cost/complexity · what-breaks-later · security when relevant). Give each refuter an explicit `model` override chosen with the selector in `/fc-build-or-fix` for the recorded author family of the claim and steelman (usually this session, which writes both). Independence is from the author, not between refuters; distinct lenses may share a qualifying family. Read each refuter's recorded model as [gate-provenance.md](../fc-build-or-fix/reference/gate-provenance.md) describes; drop any verdict with missing/unknown provenance or a model in an author's family, and report exclusions. If none qualify, report unavailable rather than SURVIVES. Include the read-only policy in each prompt:

> Try to refute this claim. You are not asked whether it is reasonable — you are asked to break it. Report `refuted: true` if you can construct a concrete scenario where the claim leads to a bad outcome, **and default to `refuted: true` when you are uncertain.** Give the scenario in 3 sentences: the conditions, what goes wrong, and the cost. If you genuinely cannot break it, report `refuted: false` and name the single assumption the claim most depends on. Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task.

## 4 — Verdict

- **SURVIVES** — majority could not refute. State the load-bearing assumption they all named.
- **REFUTED** — majority refuted. Give the strongest single scenario.
- **SPLIT** — reviewers disagree. Report the disagreement plainly; do not average it into false confidence.

Then one line on what would change the verdict.

## Caps

- **Max 3 refuters.** Fewer when a lens does not apply.
- **One round.** No re-litigating after the user responds.
- If no family outside the author's is reachable, run no refuter from the author's family, and say so.

## Known limitation

Refute-by-default sometimes rejects a good idea over an unlikely scenario. Read the scenario, and treat the verdict as evidence, not a decision.

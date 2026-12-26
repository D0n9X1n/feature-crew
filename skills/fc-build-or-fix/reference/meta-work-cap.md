# The meta-work cap

Loaded on demand by `/fc-build-or-fix`. Any change to Feature-Crew itself is **Standard track maximum**.

## Numeric caps

- **Orchestration layer** — `agents/fc-pm.md` + every `skills/*/SKILL.md` — stays **≤ 600 lines combined**.
- **Framework total** — orchestration layer + all `agents/*.md` + all skill supporting files + `hooks/routing.json` + `README.md` + `.claude/CLAUDE.md` — stays **≤ 1500 lines combined**.

Both are asserted by `tests/framework_test.sh`. If a change would push either total over, **decompose**. Never "make an exception this one time."

The orchestration cap counts *every* `SKILL.md`, not a named list, so a new skill cannot add orchestration text outside the cap.

## What counts as framework-internal

Anything that modifies:

- **Orchestration rules, gate semantics, and prompt contracts**
- **Rosters** — adding, removing, or renaming agents or skills
- **Framework-owned docs** — `agents/*.md`, `skills/**`, `hooks/**`, `README.md`, `.claude/CLAUDE.md`, top-level `docs/*.md` (excluding user-authored `docs/specs/`, `docs/plans/`, `docs/reviews/`)

## Override

The user must say explicitly that they are bypassing the meta-work cap; "just use Complex for this" is not enough; record it in the commit message as `framework-cap-override: <reason>`.

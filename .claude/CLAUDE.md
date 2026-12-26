# Feature-Crew — Agent Instructions

> The only agent instructions here; there is no `AGENTS.md`.

The canonical missing-ingredient classifier and bounded return-to-origin composition rule live in `skills/fc-build-or-fix/SKILL.md`. Point to it; do not duplicate it. On every build, fix, or change request, read that skill, classify the need, pick Just Do It / Light / Standard / Complex by complexity and risk, auto-run the first two while Standard/Complex keep their approvals unless waived, honor every hard gate, and dispatch `agents/fc-*.md` roles only where the flow calls for them. The plugin's SessionStart hook (`hooks/`) puts the same pointer into every session.

## Models

All seven installed role agents and every skill carry no `model` key; the main agent runs whatever model the user chose. For every model-authored hard-gate review, apply the artifact-author-provenance selector, exact Agent override, audit envelope, and fail-closed behavior canonical in `skills/fc-build-or-fix/reference/gates-and-dispatch.md`. Standalone `/fc-review` and `/fc-second-opinion` are not hard-gate substitutes.

## Non-negotiables

- **TDD** — no production code without an observed failing test first; docs use objective acceptance checks first
- **Verify before claiming** — run the command, read output, paste it in the same message
- **Root cause first** — a third failed fix means stop and rethink
- **No guessing** — look up facts, ask about decisions
- **YAGNI** — do not build what was not requested
- **Cross-platform parity** — `install.sh` and `install.ps1` ship together with the same flags, behavior, and output. `tests/` is dev-only and bash-only by design.

## Release process

Releases are cut by CI on tag push. The tag is last because pushing it publishes.

1. Create a milestone named for the exact version.
2. Give each distinct work item an issue assigned to that milestone.
3. Assign the PR to the milestone and close its issues with `Closes #N` lines.
4. Merge to `main` only with `.github/workflows/test.yml` green.
5. Run the `cut release` workflow on `main`, or tag `main` as `vMAJOR.MINOR.PATCH` by hand; never tag an unmerged branch.
6. `.github/workflows/release.yml` reruns the suite and publishes the release body.

**No changelog file.** The GitHub release body is generated from commits between tags and is the sole changelog. Write commit subjects worth publishing. Body structure: `## <project> <tag>`, then `### Commits`, `### Contents`, `### Validation`, `### Install`. Versioning defaults to semver; an explicit approved version decision overrides that default.

## Framework caps

Feature-Crew changes are **Standard track maximum**. Orchestration (`agents/fc-pm.md` plus every `SKILL.md`) stays ≤600 lines; framework total stays ≤1500 and under its ratcheted baseline. `tests/framework_test.sh` enforces the binding limits.

## Wiki

The wiki is Feature-Crew's documentation center; README.md keeps only an introduction, a quick start, and the features. `wiki/` is the only source of truth for the GitHub wiki: `.github/workflows/publish-wiki.yml` mirrors it there on every push to `main`. Never edit the GitHub wiki directly; browser edits are overwritten on the next publish. Each content page is an English `wiki/<Page>.md` plus a Chinese `wiki/<Page>-zh-CN.md` in a separate file. Load only the English wiki pages for routine agent context. A change that alters documented behavior updates `wiki/` in the same PR, in both languages. After merging, confirm the `Publish wiki` run for the merge commit succeeded, or reported no page changes. Link wiki pages by page name and source files by full GitHub URL.

## Layout

| What | Where |
|---|---|
| Plugin manifest and marketplace | `.claude-plugin/` |
| Skills | `skills/fc-*/SKILL.md` |
| Complex track, meta-work cap | `skills/fc-build-or-fix/reference/` |
| Role prompts | `agents/fc-*.md` |
| Session routing hook and its payload | `hooks/` |
| Self-test | `tests/framework_test.sh` |
| Behavior evals (`claude plugin eval`, run by hand) | `evals/` |
| CI, weekly health check, cloud session setup | `.github/workflows/` |
| Wiki pages (English entry points) | `wiki/Home.md`, `wiki/Usage.md`, `wiki/Architecture.md`, `wiki/Development-and-Release.md` |
| CI watcher, review-record check, cost report (run by the skills); wiki, release, and host tools | `scripts/` |

## Install

Users install the plugin as README.md says. To develop here, run `claude --plugin-dir .` or `copilot --plugin-dir .`. A release tag must equal `v` plus the `plugin.json` version; bump it in the release PR.

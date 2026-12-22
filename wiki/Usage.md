# Usage

[简体中文](Usage-zh-CN)

How to install, run, and update Feature-Crew. Back to [Home](Home).

## Install

Feature-Crew is one plugin for Claude Code and GitHub Copilot CLI. Install it in either or both:

```bash
claude plugin marketplace add D0n9X1n/feature-crew
claude plugin install feature-crew@feature-crew
copilot plugin marketplace add D0n9X1n/feature-crew
copilot plugin install feature-crew@feature-crew
```

Or run `./install.sh` (macOS / Linux / Git Bash / WSL) or `.\install.ps1` (native Windows PowerShell) from a clone: it installs or updates the plugin in each CLI on PATH, then removes an old script install from `~/.claude`. Old `fc-*` agents and skills are removed even when edited, because they would run instead of the plugin's; older files are removed only when their hash proves Feature-Crew wrote them. Nothing is removed through a link, whether the prefix, `agents`, or `skills` is linked; old `fc-*` entries there are reported. An old file or folder it cannot read or remove stops the run with exit 2 before anything changes. If the system still refuses a removal or a read later (an immutable file, a lock, a change during the run), the run lists what is left and exits 1; fix those and run it again. In Claude Code it manages only the user-scope install, so a project's own Feature-Crew settings stay. Flags: `--dry-run`, `--check`, `--uninstall`, `--prefix DIR`, `--source SRC`; `install.ps1` also accepts `-DryRun`, `-Check`, `-Uninstall`, `-Prefix DIR`, `-Source SRC`.

Skills keep their names, such as `/fc-build-or-fix`. Agents register as `feature-crew:fc-*`, such as `feature-crew:fc-qa-code`.

**Known limits.**
- An old `fc-*` skill folder is removed whole; a file inside it that becomes unreadable during the run goes with it.
- Native Windows cannot check permissions upfront, so a file it cannot remove is found only during the run (exit 1).
- Claude Code keeps one source per marketplace name: if a project declares `feature-crew` from another source, switching your install's source moves the project's too, and `--uninstall` drops the project's install while its settings stay.
- A Copilot marketplace added from a Git URL is matched by the `URL:` label Copilot prints; that path is tested only with stub CLIs.

## Daily use

After the user-wide install above, every new session in either CLI has the skills and the routing hook. Just describe the work; no command is needed. To check, run `claude plugin list` or `copilot plugin list`.

**Turn it on for a repository.** Commit this as `.claude/settings.json`; both CLIs read it:

```json
{
  "enabledPlugins": { "feature-crew@feature-crew": true },
  "extraKnownMarketplaces": {
    "feature-crew": { "source": { "source": "github", "repo": "D0n9X1n/feature-crew" } }
  }
}
```

- **Claude Code:** run these once in the repository. They write the file, and each contributor runs them once after trusting the folder:

```bash
claude plugin marketplace add D0n9X1n/feature-crew --scope project
claude plugin install feature-crew@feature-crew --scope project
```

- **Copilot CLI:** it reads the marketplace from the file. GitHub documents that it installs the enabled plugins for that repository by itself; if yours does not, run `copilot plugin install feature-crew@feature-crew`. To opt out on one machine, set the plugin to `false` in `.github/copilot/settings.local.json`.
- **Copilot in the cloud:** GitHub documents that it reads the same file.
- **Claude Code on the web:** it does not add marketplaces that a repository declares, so this file does not turn the plugin on there.

**Keep it current.** Run `/fc-update`. In Claude Code you can also turn on automatic updates in `/plugin`, on the Marketplaces tab. In Copilot CLI, `autoUpdate` works only in your user settings, not in a repository's file.

## Models and cost

The main session is the largest cost, because every turn rereads its whole context, so start a new session for unrelated work. Feature-Crew splits the rest:

| Work | Model |
|---|---|
| Main session, specs, plans, synthesis | the model you chose |
| Searches | a cheaper one; Copilot CLI's search agent already has its own default |
| Complex developer tasks that the approved plan spells out and that carry low risk | may use a cheaper one from the same vendor; trouble sends the work back to your model |
| Every hard-gate review | another family, the same reviewer as before |

A small fix still dispatches nothing. The cheaper developer has not been measured live yet; an earlier design cost 2.1 times as much in its one test run ([issue 103](https://github.com/D0n9X1n/feature-crew/issues/103)). Check your own runs with [cost-report.sh](https://github.com/D0n9X1n/feature-crew/blob/main/scripts/cost-report.sh). `/fc-review` and `/fc-second-opinion` use your session's effort; raise it (`/effort` in Claude Code) before a review that deserves more.

## Describe the need

Slash-command knowledge is optional. Feature-Crew distinguishes a directly discoverable fact, multi-source evidence, a user-owned decision, an unresolved approach, adversarial confidence in a chosen consequential decision, and an unexplained failure. It looks up the first and routes the others to the appropriate skill. A subskill resolves one category, returns to the originating flow, and that flow resumes without recursive invocation or repetition of an unchanged gap.

The exact classifier is stated once in `skills/fc-build-or-fix/SKILL.md`; this page does not duplicate it. Direct commands remain available for `/fc-research`, `/fc-grill-me`, `/fc-brainstorm`, `/fc-debug`, `/fc-explain`, `/fc-build-or-fix`, `/fc-ship`, `/fc-clean`, `/fc-review`, `/fc-second-opinion`, and `/fc-update`.

## Think first

Before building a Standard or Complex change, Feature-Crew researches the problem with `/fc-research`, compares three approaches with `/fc-brainstorm`, and asks you with `/fc-grill-me`: at least one round, the open decisions or one question confirming the plan. Just Do It changes (obvious, low-risk, reversible) skip this. To skip it for one change, say so explicitly, for example "skip the research" or "no questions, just build it"; the agent names what it skipped. "Go for it" approves a plan but skips nothing. Tests, the cross-family review, and the spec check always run.

In a Claude Code `/goal` or Copilot CLI autopilot session, or after you say "you handle all", the agent asks you nothing until that goal's cleanup and final report are done. Research and brainstorm still run. It answers its own questions and waives your approvals with its recommendation, records each as its own call, and reports them at the end. It cannot waive the cross-family review, Tech Lead approval, verification, spec compliance, or host permissions. It does not waive a UI preview either: every model it can request, its own included, critiques the preview blindly, and the preview passes only when each distinct model approves the same final revision; otherwise it stops that UI step and keeps the preview for you. When a safety, safeguard, or content-filter refusal (or model unavailability, error, or usage/rate limit) surfaces to the dispatcher on a subagent dispatch, the agent discards any refused or partial output, leaves progress files, plugin files, and local work records untouched, stops blocked if workspace files were already modified, and otherwise skips already-tried candidates, deprioritizes a refusing candidate in session memory (honoring hard-gate cross-family exclusion and any explicit user model choice), and restarts the step from zero on the next untried candidate without changing the main session's model (`GATE UNSATISFIED` at hard gates or model unavailable for non-gate dispatches if none remain; uninterrupted native within-dispatch harness fallback cannot be intercepted, and its recorded models still join provenance). On anything it cannot undo it takes the safe option: it keeps your stated requirements, stays under the size caps, keeps leftovers it cannot prove it created, and merges or releases only when the goal covers delivery. Claude Code's auto mode alone does not count: Feature-Crew still asks.

## Designing interfaces

When a Standard or Complex change alters something users see, the `fc-designer` role joins twice. Before the plan, it reads your existing screens and design system and writes a brief into the spec: the audience and main task, 4–6 color tokens, font roles, a spacing and type scale, every state (empty, loading, error, success, disabled, hover, focus), and 2–3 layouts at 1440, 768, and 375 px. It also renders a throwaway preview: one HTML file in a temp folder that shows those options side by side at the three widths and at 200% text, with real extreme content and the key states, headed by the goal, the one decision, and what is out of scope. You confirm one option together with the spec. Its code never goes into production. It also names generic AI defaults to avoid, such as Inter everywhere, purple gradients, cream with a terracotta accent, and the SaaS card kit. After the build, it judges the running interface from screenshots at those widths against the brief, Nielsen's heuristics, and WCAG 2.2 AA, requiring zero axe violations plus a keyboard walk. It also checks between those widths and at 200% text, a single-pointer alternative to every drag (WCAG 2.5.7), no cognitive test to sign in (WCAG 3.3.8), and that color is never the only signal. A model from another family runs the critique. Without a runtime it reports "cannot verify" rather than passing. The brief also names what is uniquely true of your product, plans for real content at its extremes (very long and very short text, emoji, right-to-left scripts, large numbers, long lists, translation), and refuses more generic defaults such as gradient text and cards nested in cards. The critique adds a floor that can flag but never block on its own: themed browser defaults, few choices per decision, readable line length, a real reduced-motion alternative, working touch and text scaling, and a result specific to your product. These checks are adapted from [Impeccable](https://github.com/pbakaus/impeccable) (Apache-2.0). Your stated preference or existing design system always wins over its defaults. A change to how an interface looks or behaves is never Just Do It; only a mechanical copy fix, such as spelling, stays eligible and skips the designer.

## Smallest change and reviews

For a bug fix, look for the same safe command or user action failing before the fix and passing afterward, with the same input and expected result. A green helper test alone does not prove that the reported bug is gone. For a changed data contract, QA checks one real reader with representative data. If either check is unsafe or unavailable, the report names what was not verified and why it matters.

Every writer, whether the PM session or a developer subagent, takes the first option that fully works: skip what nobody asked for, reuse what the codebase already has, then the standard library, then an installed dependency (never a new one for a few lines), then one clear line, and only then new code. It still reaches every caller, test, and fixture the change touches, fixes a bug once at its root, and never cuts validation at trust boundaries, error handling that prevents data loss, security, accessibility, the failing test, or anything you asked for. Tests are never shrunk to save lines. A deliberate shortcut with a known limit carries a `shortcut:` comment naming the limit and when to upgrade. Reviewers treat a marked shortcut as a decision, and `/fc-review` can list every marker as a ledger, tagging those that name no upgrade trigger.

QA and `/fc-review` also check two more lenses: lean (code that should not exist, a helper or library to reuse, near-copies to merge) and scale (the load they assumed, races, lists that only grow, a query per item). A lean or scale finding never displaces a correctness, security, or test-gap finding. `/fc-review` opens with what the change does, numbers its findings across Must fix, Should fix, and Nice to have so you can answer "fix 2 and 5", and ends with a verdict and a `Not checked:` line. Every final report ends with what was not checked. These practices are adapted from [Ponytail](https://github.com/DietrichGebert/ponytail) (MIT).

## Session routing

Skills run only when the model chooses them, so a code change can skip `/fc-build-or-fix`, especially when a small first request grows into a new repository, a refactor, or a release. The plugin's SessionStart hook puts a short routing contract into the session: in Claude Code at startup, resume, `/clear`, and compaction; in GitHub Copilot CLI at session start and resume. It prints [routing.json](https://github.com/D0n9X1n/feature-crew/blob/main/hooks/routing.json), which points code changes at `/fc-build-or-fix`, re-routes scope that grows mid-task, and names `/fc-ship` for pushing, merging, releasing, and cleanup and `/fc-review` for work that skipped the pipeline. A question that needs evidence goes to `/fc-research`, a choice between approaches to `/fc-brainstorm`, an unexplained failure to `/fc-debug`, and a simple question gets a direct answer; autonomous sessions follow *Think first* above. It also sets a plain answer style, adapted from the [caveman](https://github.com/JuliusBrussee/caveman) and [shuorenhua](https://github.com/MrGeDiao/shuorenhua) skills: lead with the answer in your language, use short sentences and common words, cut filler but keep every fact, qualifier, and negation, keep code and errors exact, write safety warnings and destructive-action confirmations in full, and trim padding, never reasoning. Your own output style or request wins over it. The text is a pointer, not enforcement: it makes routing far more likely, not certain. To turn it off, disable the plugin with `claude plugin disable feature-crew@feature-crew` or `copilot plugin disable feature-crew@feature-crew`.

**Known limits.**
- Copilot CLI has no hook source after compaction, so a compacted Copilot session relies on the skill descriptions alone ([copilot-cli#5225](https://github.com/github/copilot-cli/issues/5225)). Whether Copilot's interactive `/clear` re-injects the text is untested; only session start and resume are verified.
- Claude Code on native Windows needs Git for Windows for this hook. Without Git Bash, Claude Code runs hooks in PowerShell, where the hook cannot read its install path; it fails without blocking the session.

## Cleaning up

Once a goal is achieved, Feature-Crew finishes with `/fc-clean`. It never runs while a `/goal` or Copilot autopilot objective is still unmet. It archives the outcome first: committed, pushed, merged as authorized, and reported. Then it removes only what the task can prove it created: temp roots, worktrees, merged branches, stashes, background processes, and stale remote-tracking refs, with no backups. Anything dirty, unmerged, in use, or of unknown origin is kept and listed in one question. Run `/fc-clean` or say "clean up" to start it yourself.

## Updating

Run `/fc-update`. It updates the plugin through each CLI's own commands, reports the installed version, and reports any old script install left in `~/.claude`; remove that with `./install.sh --dry-run`, then `./install.sh`. Start a new session afterwards, or run `/reload-plugins` in Claude Code.

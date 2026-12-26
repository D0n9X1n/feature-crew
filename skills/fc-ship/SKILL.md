---
name: fc-ship
description: Finishes a pull request — watches CI in the background with a callback to the main agent on failure, merges only a verified head, optionally releases, and always cleans up. Use when authorized work needs pushing, CI watching, merging, releasing, or post-merge cleanup, including the hand-off from /fc-build-or-fix. Do NOT use for writing, fixing, or diagnosing code (use /fc-build-or-fix or /fc-debug) or for reviewing a PR (use /fc-review).
---

# fc-ship

`<scripts>` below is this plugin's `scripts/` folder, two levels above this file's folder: [ci-watch.sh](../../scripts/ci-watch.sh), [cost-report.sh](../../scripts/cost-report.sh). Before every dispatch (`Agent`, or Copilot `task`) or verdict here, load [gates-and-dispatch.md](../fc-build-or-fix/reference/gates-and-dispatch.md) unless its full text is in your context now; if it cannot be loaded, do not dispatch or judge.

## 1 — Authorize

Commit, push, PR, merge, and tag/publish are separate authorizations; none implies another. Closing a pull request or issue, or cancelling a run, that this task did not create needs its own approval; its own superseded runs it may cancel. "No open pull requests" means finish them: closing one unmerged is a different outcome, so ask. Under autonomy leave it open, or merge it when the goal covers that, and report it. Ask for every missing approval in one question up front, then do only what is approved. In an autonomous session (*Think first* in `/fc-build-or-fix`), ask nothing: the goal or instruction is the approval, and merge or release only when it covers delivery.

## 2 — Push

Before the first push, run `bash <scripts>/ci-watch.sh --preflight`; tell the user about every `warn:` line and ask them to check the Actions tab.

An early push, only when the user prefers one, needs the name search of [smallest-change.md](../fc-build-or-fix/reference/smallest-change.md) with the tests it finds, lint, and the tests of the changed code to pass; report what has not run yet. It is never a done claim: the merge still needs the full suite or green CI on the exact reviewed head.

## 3 — Watch CI

After each push, record the head SHA. Name every workflow this push must start, from each file's triggers and filters. The main agent itself — never a subagent, because a background task notifies whoever started it — starts one background watch on the recorded head, `bash <scripts>/ci-watch.sh --pr <pr> --head <sha> --expect <file>`, and keeps working meanwhile. Repeat `--expect` per workflow, write `<file>:<event>` for a trigger other than `pull_request`, or use `--expect none`. The watch waits through network errors and reruns only jobs that never got a runner, for 8 hours.

## 4 — Read the outcome

Read the `outcome:`, `check:`, and `next:` lines. Only `passed` allows a merge or a tag. `no-ci`, and `none-expected` once you have confirmed it, ship on the local suite. `not-started` is neither a pass nor "no checks": block the merge and the tag, and name the Actions tab. For `retry-limit`, pass on the command that continues without this session. Report every other outcome; watch again only once its cause is gone.

## 5 — Failure

Fetch `gh run view <id> --log-failed`, taking the run id from the failed check link. Return head, run, and log evidence to the calling flow, which routes it to `/fc-debug` and fixes under its own gates; invoked directly, fc-ship routes it itself. Before calling a failure a flake, follow [checks.md](../fc-build-or-fix/reference/checks.md). After a fix, shipping resumes only on a new, verified head. A failure that `checks.md` lets pass still needs green required checks on the exact reviewed head.

## 6 — Merge

Put the cost in the PR of Standard or Complex work: `bash <scripts>/cost-report.sh --pr <pr> <session record>`.

Right before the irreversible step, re-verify head, gates, and approval. Run `git fetch origin <base>` and require the PR head to contain the current base tip: `git merge-base --is-ancestor origin/<base> <head>`. If the base advanced: rebase and push only the feature branch with `git push --force-with-lease=<branch>:<old-head> origin <branch>` (fc-ship never pushes the base), rerun the full suite and CI on the new head, and compare with `git range-diff origin/<base> <old-head> <head>`. A PR whose merge commit must survive is updated with `git merge origin/<base>` and a plain push instead, never a rebase. Parts changed by conflict resolution get a cross-family re-review (selector in `/fc-build-or-fix`).

Choose `<method>`: the repository's written rule; else `--merge` when the PR carries a merge commit that brings in another repository's history; else `--squash`, or a method GitHub allows when it forbids that. Name the method and its reason in the report. Then run `gh pr merge <pr> <method> --match-head-commit <sha>` with no bypass (`--admin`, `--auto`) and no `--delete-branch`. Confirm the merge through PR metadata (`gh pr view <pr> --json state,mergeCommit`; `state` is `MERGED`), fetch the base, and verify the merged tree equals the head tree: `git diff --quiet <head> <merge-commit>`. If it still differs: stop and report; the goal is unfinished, so do not clean up. Watch what the merge starts: `bash <scripts>/ci-watch.sh --ref <base> --head <merge-commit> --expect <file>`.

## 7 — Release

Release only when approved: run the whole product once as *Runtime proof* in [run-discipline.md](../fc-build-or-fix/reference/run-discipline.md) says, tag the verified base commit, push the tag last, watch the release run in the background (`bash <scripts>/ci-watch.sh --ref <tag> --head <merge-commit> --expect <file>`), and verify the published body.

## 8 — Clean up

Cleanup is mandatory when shipping ends. Once the goal is achieved, finish with `/fc-clean`; until then, keep the receipts.

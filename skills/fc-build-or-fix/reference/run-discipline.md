# Run discipline

Loaded by `/fc-build-or-fix` at entry and on resume.

## Feedback
Check every incoming finding, such as QA results or PR comments, against the code and spec before acting on it. Reproduce a runnable failure before fixing it. Reject or defer an unsupported claim with a stated reason.

## Checkpoint
After each task or gate transition, and before a requested handoff or compaction, refresh a checkpoint of at most 25 lines at `$(git rev-parse --git-path fc-checkpoint.md)`, which is git-private and worktree-local. Record worktree and HEAD, approvals, stage, next action, blockers, and evidence and provenance links. When the track starts, list its remaining required steps, through `/fc-ship` and `/fc-clean`, and mark each done, not needed, or skipped, with a reason. Only a step that the user or a rule lets you drop may be skipped: a hard gate or required review marked skipped, or a step without a mark, blocks the done claim. Tell the user about a skip when it happens. On resume, reconcile HEAD, status, and diff against it, and re-verify stale evidence. Record a receipt, as `/fc-clean` defines it, for each leftover you create, with temp files under one `mktemp -d` root.

## Small context
Every turn rereads the whole session, so keep bulk out of it. Send output that may be long to a temp file, then print the exit status, the summary, and every failure. Read the ranges you need, and do not reread a file already in context unless it changed. Where the track allows dispatches, hand broad reading to a search helper that returns findings with sources; Just Do It reads directly. A done claim still shows its command and result.

## Change size
Load [smallest-change.md](smallest-change.md) before writing production code, and paste it into every developer task. End every final report with one line, `Skipped:` (each skipped step, or "none") and `Not checked:` with any risk the user must know.

## Runtime proof
Changed user-visible behavior needs actual CLI/API execution or rendered interaction, with output or screenshot evidence. Existing end-to-end evidence counts; static or unit tests alone do not. For a bug, rerun the original safe action at the same entry point with the same input and expected result; show the failure before the fix and the passing result after it. If replay is unsafe or unavailable, report the original surface as `Not checked`; never repeat a destructive or external side effect for proof. If the runtime is unavailable, do not claim done. Non-behavioral changes state "N/A". Before a release, or when several parts merge into one branch, also run the built, packaged product once on each supported system CI offers, through its main user actions, with one time measurement against the previous release.

## Failing checks
When a test fails or generated cases are your evidence, load [checks.md](checks.md). Only when the diff touches CI workflow files, load [ci-changes.md](ci-changes.md) and paste it into the review dispatch.

## Filing issues
Name the target repository in one line first; if the conversation fits more than one, ask. Search open and recently closed issues, and add evidence to a match instead of filing. Search again right after filing; if two match, keep the lower number and close only the one this session opened.

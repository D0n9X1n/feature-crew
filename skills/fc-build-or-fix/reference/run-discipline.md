# Run discipline

Loaded by `/fc-build-or-fix` at entry and on resume.

## Feedback
Check every incoming finding, such as QA results or PR comments, against the code and spec before acting on it. Reproduce a runnable failure before fixing it. Reject or defer an unsupported claim with a stated reason.

## Checkpoint
After each task or gate transition, and before a requested handoff or compaction, refresh a checkpoint of at most 25 lines at `$(git rev-parse --git-path fc-checkpoint.md)`, which is git-private and worktree-local. Record worktree and HEAD, approvals, stage, next action, blockers, and evidence and provenance links. On resume, reconcile HEAD, status, and diff against it, and re-verify stale evidence. Record a receipt, as `/fc-clean` defines it, for each leftover you create, with temp files under one `mktemp -d` root.

## Change size
Load [smallest-change.md](smallest-change.md) before writing production code, and paste it into every developer task. End every final report with `Not checked:` and any risk the user must know.

## Runtime proof
Changed user-visible behavior needs actual CLI/API execution or rendered interaction, with output or screenshot evidence. Existing end-to-end evidence counts; static or unit tests alone do not. For a bug, rerun the original safe action at the same entry point with the same input and expected result; show the failure before the fix and the passing result after it. If replay is unsafe or unavailable, report the original surface as `Not checked`; never repeat a destructive or external side effect for proof. If the runtime is unavailable, do not claim done. Non-behavioral changes state "N/A".

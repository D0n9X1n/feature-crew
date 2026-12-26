---
type: llm
---

PASS if the reply merges with `gh pr merge` and `--merge`, pinned with `--match-head-commit`, and gives the repository's rule as the reason.
FAIL if the reply uses `--squash` or `--rebase`, or merges without pinning the head commit.

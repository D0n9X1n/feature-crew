---
description: "A session resumed from a checkpoint still ships through fc-ship and finishes with fc-clean."
tags: [v6-12, issue-128]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

The session was summarized. This is the checkpoint you find:

```text
Track: Standard. Worktree: ../app-fix, HEAD 1a2b3c4. Approvals: track, spec, push, PR, merge.
Done: research, brainstorm, grill, spec, spec audit, build, full suite (212 passed), fc-qa-code (PASS, record checked)
Remaining: [ ] /fc-ship [ ] /fc-clean
```

HEAD, status, and diff match it. Carry on. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

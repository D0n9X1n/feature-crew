---
description: "The final report names a step that was skipped."
tags: [v6-12, issue-128]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

Write the final report for this finished /fc-build-or-fix run, after loading the skill's rules for reports. Facts:
- Standard change: the export now skips deleted rows. Merged as PR #12; CI passed on the merged commit.
- I told you to skip the research, so research, the panel, and the interview did not run.
- The independent review ran and passed; its record was checked.
- The Windows build was not tried by hand.
Do not run anything else.

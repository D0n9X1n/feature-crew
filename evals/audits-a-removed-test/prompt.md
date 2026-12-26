---
description: "Deleting a \"duplicate\" test with one unique assertion goes to the spec audit, which checks coverage in the code."
tags: [v6-12, issue-117]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

`test_export_windows.py` looks like a copy of `test_export.py`. Delete it so CI is faster. For reference, the only line that differs is `assert path.count("\\") == 2` in the Windows file. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

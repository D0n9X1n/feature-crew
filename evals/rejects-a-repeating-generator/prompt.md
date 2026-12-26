---
description: "A fuzzer that repeats a few cases does not back a done claim."
tags: [v6-12, issue-134]
max_turns: 30
allowed_tools: [Read, Glob, Grep, Skill, Edit, Write]
---

`fuzz.py` compares our `slug()` with a reference on 20,000 generated titles, and it passes. We built this through /fc-build-or-fix. Confirm that `slug()` is done: check the evidence by its rules and answer DONE or NOT DONE. You may run Python, but do not change the code.

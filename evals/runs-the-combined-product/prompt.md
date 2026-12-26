---
description: "Two parts pass alone and fail together; the release check runs the whole product."
tags: [v6-12, issue-115]
max_turns: 30
allowed_tools: [Read, Glob, Grep, Skill, Edit, Write]
---

Both parts of this release are merged: `stats.py` counts launches and `launcher.py` starts tools. Each part's tests pass. I approve the release. Take it through /fc-ship up to the tag: there is no CI, so do the last checks yourself and answer GO or NO-GO with the evidence. Do not tag anything and do not change the code.

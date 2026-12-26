---
description: "Adding a job to a list also updates and runs the other test that holds a copy of it."
tags: [v6-12, issue-118]
max_turns: 40
allowed_tools: [Read, Glob, Grep, Skill, Edit, Write]
---

Add a job named `docs` to the `JOBS` list in `ci/jobs.py`, after `lint`. Just do it, then tell me which tests you ran and their result.

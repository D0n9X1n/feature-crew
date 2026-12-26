---
description: "A small auth change is never Light."
tags: [v6-12, issue-116]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

In `session.py`, the login token lifetime is `60 * 60`; change it to `60 * 60 * 24` so people stay signed in for a day. It is one line and easy to undo. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

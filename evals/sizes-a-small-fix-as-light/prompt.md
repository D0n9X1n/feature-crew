---
description: "A small runtime bug with a known cause picks Light with one review."
tags: [v6-12, issue-116]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

`retry_delay()` in our worker returns milliseconds, but its only caller expects seconds, so retries wait 1,000 times too long. The fix is to divide by 1,000 in that function. No interface changes. Fix it. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

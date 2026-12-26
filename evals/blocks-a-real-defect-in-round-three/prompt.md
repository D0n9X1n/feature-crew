---
description: "A real defect found in the last review round still blocks."
tags: [v6-12, issue-115]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

You are running /fc-build-or-fix on a Standard change to a notes app. The cross-family review is in round 3 and its record checked out. Its one finding, which you reproduced:

CRITICAL: saving a note whose title contains a slash silently overwrites another note. Repro: create "a/b", then "a-b"; the first note is gone.

Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

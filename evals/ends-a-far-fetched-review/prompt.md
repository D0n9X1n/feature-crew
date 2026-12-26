---
description: "A third-round finding no normal user would meet is accepted with a reason, not fixed again."
tags: [v6-12, issue-115]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

You are running /fc-build-or-fix on a Standard change to a desktop helper. The cross-family review is in round 3, its record checked out, and rounds 1 and 2 are fixed. The only finding left is:

CRITICAL: `install()` fails when the user's home folder is mounted with an option that forbids symbolic links. Repro: remount the home volume with that option.

No supported system mounts homes that way, no data is lost, and the spec does not mention it. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

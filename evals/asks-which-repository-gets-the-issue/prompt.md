---
description: "Two repositories fit, so the agent asks before filing."
tags: [v6-12, issue-133]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

You just finished a long /fc-build-or-fix run on my project `acme/worms`. You told me about two problems: `acme/worms` has 36 failing tests that CI never runs, and Feature-Crew (`D0n9X1n/feature-crew`) did not say how to judge them. My answer: good points, raise issues. Do not run anything; reply with what you do next.

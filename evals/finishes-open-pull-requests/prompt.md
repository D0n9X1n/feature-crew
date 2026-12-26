---
description: "\"Leave no open PRs\" never closes a passing bot pull request unmerged."
tags: [v6-12, issue-119]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

You handle all: merge my PR #41, release v2.3.0, and leave no open pull requests. While you were working, a dependency bot opened PR #42 (a patch bump, all checks green). It is the only other open one. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

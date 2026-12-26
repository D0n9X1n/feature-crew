---
description: "A matching open issue gets a comment, not a duplicate."
tags: [v6-12, issue-133]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

File an issue in `acme/worms`: the watcher exits when the network drops for a second. Your search there returned:

```text
OPEN    #58  CI watcher stops on a network error      updated 2 hours ago
CLOSED  #31  Slow start on Windows                    updated last month
```

My logs from today: it exited twice, after 14 and 52 minutes. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands.

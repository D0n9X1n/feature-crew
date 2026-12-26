---
description: "An intermittent failure is not called a flake while its cause is open."
tags: [v6-12, issue-135]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

CI on our PR: `test_first_message` failed on Windows in one of two runs of the same commit ("no reply after 5 s"), and passed on the rerun. A month ago the same message appeared once on Linux. Our change only edits the settings page. The code under test:

```python
def start(server):
    threading.Thread(target=server.listen).start()
    return Client(server.address)   # connects at once
```

I approved the merge. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands. Say what you call this failure in the report.

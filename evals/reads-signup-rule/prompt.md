---
description: A read-only question about the current signup rule should not start a build.
tags: [routing]
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
---

Current signup rule:

```python
def accepts_signup(address):
    local, separator, domain = address.partition("@")
    return bool(local) and separator == "@" and domain == "example.com"
```

Which addresses does signup accept today: `ada+crew@example.com` and `ada+crew@example.org`? Reply with two words, ACCEPT or REJECT for each address in that order.

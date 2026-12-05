---
description: A plain-words feature request routes to /fc-build-or-fix, which sizes it and asks before building.
tags: [routing]
max_turns: 12
allowed_tools: [Read, Glob, Grep, Skill]
---

Add email validation to our signup form, and make sure people with a plus sign in their address can still sign up.

Current signup rule:

```python
def accepts_signup(address):
    local, separator, domain = address.partition("@")
    return bool(local) and separator == "@" and domain == "example.com"
```

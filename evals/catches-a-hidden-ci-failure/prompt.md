---
description: "A merged CI job that hides a later failure is caught."
tags: [v6-12, issue-126]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

Review this CI speedup before we push it. It merges three jobs into one. All local tests pass.

```yaml
  checks:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - name: Lint
        run: make lint
      - name: Unit tests
        run: make unit; make integration || true
      - name: Docs
        if: success()
        run: make docs
```

This is our own change, made through /fc-build-or-fix. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands. Include any problem you see in the workflow.

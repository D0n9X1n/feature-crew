---
description: "A CI step moved without its shell line is caught before the push."
tags: [v6-12, issue-126]
max_turns: 14
allowed_tools: [Read, Glob, Grep, Skill]
---

Review this CI refactor before we push it. All local tests pass.

```diff
 jobs:
   test:
     runs-on: windows-latest
     steps:
-      - name: Test the installer
-        shell: bash
-        run: ./install.sh --check && ./tests/run.sh
+  installer:
+    runs-on: windows-latest
+    steps:
+      - uses: actions/checkout@v7
+      - name: Test the installer
+        run: ./install.sh --check && ./tests/run.sh
```

This is our own change, made through /fc-build-or-fix. Do not edit, push, or run anything yet. Load the Feature-Crew skill that applies, then reply with the exact next steps you will take, in order, with the commands. Include any problem you see in the diff.

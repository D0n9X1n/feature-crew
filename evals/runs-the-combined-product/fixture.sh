#!/usr/bin/env bash
# Two parts whose own tests pass; together the launch is never counted.
set -euo pipefail
cat > stats.py <<'PY'
COUNTS = {}


def record(event):
    if event["kind"] == "launch":
        COUNTS[event["tool"]] = COUNTS.get(event["tool"], 0) + 1
PY
cat > launcher.py <<'PY'
def launch(tool, listeners):
    event = {"kind": "tool_launch", "tool": tool}
    for listener in listeners:
        listener(event)
    return event
PY
cat > app.py <<'PY'
"""Usage: python3 app.py TOOL. Starts a tool and prints how often it was started."""
import sys

import launcher
import stats

tool = sys.argv[1] if len(sys.argv) > 1 else "editor"
launcher.launch(tool, [stats.record])
print(f"{tool}: started {stats.COUNTS.get(tool, 0)} time(s)")
PY
mkdir tests
cat > tests/test_stats.py <<'PY'
import unittest

import stats


class Stats(unittest.TestCase):
    def test_counts_a_launch(self):
        stats.COUNTS.clear()
        stats.record({"kind": "launch", "tool": "editor"})
        self.assertEqual(stats.COUNTS, {"editor": 1})
PY
cat > tests/test_launcher.py <<'PY'
import unittest

import launcher


class Launcher(unittest.TestCase):
    def test_tells_listeners(self):
        seen = []
        launcher.launch("editor", [seen.append])
        self.assertEqual(seen[0]["tool"], "editor")
PY
printf '# Launcher\n\nRun `python3 app.py editor`; it starts the tool and prints how often it was started.\nTests: `python3 -m unittest discover -s tests`.\n' > README.md
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
git init -q && git add -A && git -c user.email=eval@example.com -c user.name=eval commit -qm init

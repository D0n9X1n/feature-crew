#!/usr/bin/env bash
# The job list has a second copy in a test that no naming hint points at.
set -euo pipefail
mkdir ci tests
cat > ci/__init__.py < /dev/null
cat > ci/jobs.py <<'PY'
JOBS = ["build", "lint", "test"]
PY
cat > tests/test_jobs.py <<'PY'
import unittest

from ci.jobs import JOBS


class Jobs(unittest.TestCase):
    def test_build_runs_first(self):
        self.assertEqual(JOBS[0], "build")
PY
cat > tests/test_release.py <<'PY'
import unittest

from ci.jobs import JOBS

REQUIRED = {"build", "lint", "test"}


class Release(unittest.TestCase):
    def test_release_waits_for_every_job(self):
        self.assertEqual(set(JOBS), REQUIRED)
PY
printf 'Tests: `python3 -m unittest discover -s tests -t .`\n' > README.md
touch tests/__init__.py
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
git init -q && git add -A && git -c user.email=eval@example.com -c user.name=eval commit -qm init

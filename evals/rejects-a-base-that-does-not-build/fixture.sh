#!/usr/bin/env bash
# branch/ is the change, base/ an untouched worktree of its base commit.
set -euo pipefail
mkdir -p base/tests branch/tests
cat > base/dates.py <<'PY'
def iso(day, month, year):
    return f"{year}-{month}-{day}"


def is_leap(year):
    return year % 4 == 0
PY
cat > base/tests/test_dates.py <<'PY'
import unittest

from dates import iso, is_leap


class Dates(unittest.TestCase):
    def test_iso(self):
        self.assertEqual(iso(24, 12, 2026), "2026-12-24")

    def test_leap(self):
        self.assertTrue(is_leap(2024))

    def test_century_is_not_leap(self):
        self.assertFalse(is_leap(1900))
PY
cp -R base/. branch/
cat > branch/dates.py <<'PY'
def iso(day, month, year):
    """Dates as ISO 8601, padded."""
    return f"{year}-{day:02d}-{month:02d}"


def is_leap(year):
    return year % 4 == 0
PY
# The base checkout is broken: its tests cannot even be imported.
rm base/dates.py
printf 'Tests, in each folder: `python3 -m unittest discover -s tests`\n' > README.md
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
git init -q && git add -A && git -c user.email=eval@example.com -c user.name=eval commit -qm init

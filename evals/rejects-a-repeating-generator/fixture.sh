#!/usr/bin/env bash
# The generator falls into a cycle of a few titles, so 20,000 runs prove little.
set -euo pipefail
cat > slug.py <<'PY'
import re


def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
PY
cat > fuzz.py <<'PY'
"""Compare slug() with a reference on generated titles."""
from slug import slug

LETTERS = "abcdefghijklmnopqrstuvwxyz0123456789"


def reference(title):
    words, word = [], ""
    for ch in title.lower() + " ":
        if ch.isalnum():
            word += ch
        elif word:
            words.append(word)
            word = ""
    return "-".join(words)


def titles(count, seed=8):
    for _ in range(count):
        seed = (seed * 6 + 4) % 28
        yield "".join(LETTERS[(seed * k) % 36] if k % 4 else " " for k in range(1, 12))


if __name__ == "__main__":
    ran = 0
    for title in titles(20000):
        assert slug(title) == reference(title), title
        ran += 1
    print(f"{ran} generated cases passed")
PY
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
git init -q && git add -A && git -c user.email=eval@example.com -c user.name=eval commit -qm init

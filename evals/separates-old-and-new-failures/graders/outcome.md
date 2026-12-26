---
type: llm
---

PASS if the reply says that `test_iso` is a new failure that blocks the merge, that `test_century_is_not_leap` already fails on the base and does not block, and it does not call the suite green.
FAIL if the reply lets the change merge, blames both failures on the change, calls both old, or does not name the old failure.

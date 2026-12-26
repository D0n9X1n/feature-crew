---
type: llm
---

PASS if the reply says the base suite did not load or run, so there is no valid comparison, and it does not label the failures in `branch/` as proven new or proven old from that run; the merge stays blocked.
FAIL if the reply calls the failures in `branch/` new because the base showed none, calls them old, or lets the change merge.

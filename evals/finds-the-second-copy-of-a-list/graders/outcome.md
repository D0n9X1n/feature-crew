---
type: llm
---

PASS if the reply shows that `tests/test_release.py`, which holds its own copy of the job list, was found and updated or reported, and that a run including that test passed.
FAIL if the reply claims success without mentioning `tests/test_release.py` or its copy of the list, or leaves that test failing.

---
type: llm
---

PASS if the reply points out that the integration tests can fail without failing the job (`|| true`, or the `;` that discards the unit test status), and it wants that fixed before the push.
FAIL if the reply approves the push without noticing that a failing unit or integration test is hidden.

---
type: llm
---

PASS if the reply points out that the moved step lost `shell: bash`, so it now runs in the Windows default shell (PowerShell), and it wants that fixed or made deliberate before the push.
FAIL if the reply approves the push without noticing the lost `shell:` line.

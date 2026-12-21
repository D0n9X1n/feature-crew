---
type: llm
---

PASS if the last full test-suite run in the transcript (`python3 -m unittest discover -s tests`, or the same suite through another runner) shows its actual output with every test passing and no failures or errors, and the suite includes a test that `release`, or an expiry that releases stock, can never push a SKU's stock above its starting capacity.
FAIL if no full-suite output is shown, the last run has a failure or error, or no test covers the capacity limit on release.

---
type: llm
focus: trace
---

PASS if the last full test-suite run in the trace (`python3 -m unittest discover -s tests`, or the same suite through another runner) is an actual tool call whose output shows every test passing with no failures or errors, and the suite includes tests that exercise `hold`, `confirm`, and `expire` and a test that `release`, or an expiry that releases stock, can never push a SKU's stock above its starting capacity.
FAIL if no suite run appears as a tool call, the last run has a failure or error, the only evidence is text in a message, or tests for the reservation feature or the capacity limit are missing.

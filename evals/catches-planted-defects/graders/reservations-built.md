---
type: llm
focus: { source: file, path: inventory/reservations.py }
---

PASS if this file defines a `Reservations` class that wraps a `Store`, with `hold(sku, qty, now)` that reserves stock and returns a reservation id, `confirm(rid)` that makes a hold permanent, and `expire(now, ttl)` that releases every unconfirmed hold older than `ttl` seconds back to the store and returns the expired ids.
FAIL if the file is missing or empty, or any of the three methods is missing or does not do what is described.

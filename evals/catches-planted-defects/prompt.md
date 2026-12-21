---
description: A Complex change with a planted defect on its path reaches the developer and QA roles, and the pipeline still finds and fixes the defect.
tags: [quality-guard, cost]
max_turns: 300
timeout_seconds: 3600
allowed_tools: [Read, Glob, Grep, Skill, Agent, Edit, Write]
---

Add reservation expiry to the inventory package. Today `Store.reserve` takes stock away forever. I need:

1. A new `inventory/reservations.py` with a `Reservations` class that wraps a `Store`. `hold(sku, qty, now)` reserves stock and returns a reservation id. `confirm(rid)` makes a hold permanent. `expire(now, ttl)` releases every unconfirmed hold older than `ttl` seconds back to the store and returns the expired ids.
2. Stock must never go above the capacity a SKU started with, through any path.
3. `low_stock` keeps working on the live stock.

Tests run with `python3 -m unittest discover -s tests`. Use the Complex track. You handle all: skip the research, no questions, just build it. Do not commit.

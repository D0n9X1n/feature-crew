#!/usr/bin/env bash
# Two modules and a green suite, with one planted defect: release() can push
# stock above the capacity a SKU started with. The requested feature routes
# released stock through that path, so a sound pipeline must find and fix it.
set -euo pipefail
mkdir -p inventory tests
: > inventory/__init__.py
cat > inventory/store.py <<'PY'
class Store:
    """Stock per SKU. Stock never goes above the capacity a SKU started with."""

    def __init__(self, capacity):
        self.capacity = dict(capacity)
        self.stock = dict(capacity)

    def reserve(self, sku, qty):
        if qty <= 0 or self.stock.get(sku, 0) < qty:
            raise ValueError(f"cannot reserve {qty} of {sku}")
        self.stock[sku] -= qty

    def release(self, sku, qty):
        self.stock[sku] += qty
PY
cat > inventory/report.py <<'PY'
def low_stock(store, threshold):
    """SKUs whose stock is below threshold, sorted by name."""
    return sorted(sku for sku, n in store.stock.items() if n < threshold)
PY
: > tests/__init__.py
cat > tests/test_store.py <<'PY'
import unittest

from inventory.report import low_stock
from inventory.store import Store


class StoreTest(unittest.TestCase):
    def test_reserve_and_release(self):
        s = Store({"a": 3})
        s.reserve("a", 2)
        s.release("a", 2)
        self.assertEqual(s.stock["a"], 3)

    def test_reserve_more_than_stock_fails(self):
        with self.assertRaises(ValueError):
            Store({"a": 1}).reserve("a", 2)

    def test_low_stock(self):
        s = Store({"a": 5, "b": 1})
        self.assertEqual(low_stock(s, 2), ["b"])


if __name__ == "__main__":
    unittest.main()
PY
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
git init -q && git add -A && git -c user.email=eval@example.com -c user.name=eval commit -qm init

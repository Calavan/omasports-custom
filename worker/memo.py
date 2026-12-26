"""In-memory reuse of parsed provider responses between polls."""

from __future__ import annotations

import threading
import time
from typing import Any


class TimedCache:
    """Small in-memory cache of parsed responses, so polls skip unchanged data."""

    def __init__(self, max_entries: int = 128) -> None:
        self._lock = threading.Lock()
        self._max_entries = max_entries
        self._items: dict[str, tuple[float, Any]] = {}

    def get(self, key: str, ttl: float) -> Any | None:
        with self._lock:
            item = self._items.get(key)
        if item is None or time.monotonic() - item[0] >= ttl:
            return None
        return item[1]

    def put(self, key: str, value: Any) -> None:
        with self._lock:
            self._items.pop(key, None)
            self._items[key] = (time.monotonic(), value)
            while len(self._items) > self._max_entries:
                del self._items[next(iter(self._items))]

"""Periodic job archiving RTDB /live_telemetry snapshots into Firestore telemetry_history."""

from __future__ import annotations

import time
from typing import Any

from app.core.firebase import DataStore, get_datastore


def archive_telemetry_snapshot(store: DataStore | None = None, now_ts: int | None = None) -> list[dict[str, Any]]:
    """Sample all zones from RTDB live_telemetry and persist flat history documents."""
    ds = store or get_datastore()
    now = int(now_ts if now_ts is not None else time.time())
    live = ds.get_live_telemetry()
    archived: list[dict[str, Any]] = []
    for zone_id, reading in live.items():
        if not isinstance(reading, dict):
            continue
        doc = {
            "zone_id": zone_id,
            "timestamp": int(reading.get("last_updated") or now),
            "soil_moisture": float(reading.get("soil_moisture", 0.0)),
            "temperature": float(reading.get("temperature", 0.0)),
            "air_humidity": float(reading.get("air_humidity", 0.0)),
            "luminosity": float(reading.get("luminosity", 0.0)),
            "water_tank_level": float(reading.get("water_tank_level", 0.0)),
            "co_level": float(reading.get("co_level", 0.0)),
            "rain": bool(reading.get("rain", False)),
        }
        archived.append(ds.append_telemetry_history(doc))
    return archived

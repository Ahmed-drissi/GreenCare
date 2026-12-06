"""Periodic job archiving live telemetry snapshots."""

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
        timestamp = int(reading.get("last_updated") or now)
        archived.append({
            "id": f"snapshot:{zone_id}:{timestamp}",
            "zone_id": zone_id,
            "timestamp": timestamp,
            "soil_status": reading.get("soil_status") or ("Dry" if float(reading.get("soil_moisture", 50.0)) < 45.0 else "Wet"),
            "rain_status": reading.get("rain_status") or ("Rain" if reading.get("rain") else "No Rain"),
            "gas_status": reading.get("gas_status") or ("Gas Detected" if float(reading.get("co_level", 16.0)) >= 100.0 else "Clean Air"),
            "light_status": reading.get("light_status") or "Bright",
            "soil_moisture": float(reading.get("soil_moisture", 0.0)),
            "temperature": float(reading.get("temperature", 0.0)),
            "air_humidity": float(reading.get("air_humidity", 0.0)),
            "luminosity": float(reading.get("luminosity", 0.0)),
            "water_tank_level": float(reading.get("water_tank_level", 0.0)),
            "co_level": float(reading.get("co_level", 0.0)),
            "rain": bool(reading.get("rain", False)),
        })
    ds.save_telemetry_history(archived)
    return archived

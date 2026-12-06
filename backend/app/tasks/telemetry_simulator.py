"""Hardware ESP32 Telemetry Simulator & Autonomous Control Engine via APScheduler."""

from __future__ import annotations

import logging
import math
import random
import time
from typing import Any

from app.core.firebase import DataStore, format_esp_telemetry_payload, get_datastore

logger = logging.getLogger(__name__)
_rng = random.Random()

RAIN_START_MOISTURE = 45.0
RAIN_TARGET_MOISTURE = 64.0
AUTO_IRRIGATE_START_MOISTURE = 30.0
AUTO_IRRIGATE_STOP_MOISTURE = 68.0
TANK_SAFETY_CUTOFF_PCT = 15.0
TANK_AUTO_START_MIN_PCT = 20.0
CO_DANGER_PPM = 50.0


def _clamp(val: float, low: float, high: float) -> float:
    return max(low, min(high, val))


def _upsert_sensor_alert(
    ds: DataStore,
    alert_id: str,
    zone_id: str,
    anomaly_type: str,
    now: int,
    confidence: float = 1.0,
) -> None:
    existing = ds.get_active_anomalies().get(alert_id)
    if existing and not existing.get("acknowledged", False) and existing.get("anomaly_type") == anomaly_type:
        return
    ds.upsert_active_anomaly(
        alert_id,
        {
            "zone_id": zone_id,
            "plant_id": "esp32_controller",
            "anomaly_type": anomaly_type,
            "confidence": confidence,
            "timestamp": now,
            "acknowledged": False,
        },
    )


def evaluate_esp32_automation(
    store: DataStore | None = None,
    now_ts: int | None = None,
) -> dict[str, Any]:
    """Run ESP32 autonomous greenhouse rules against live RTDB telemetry & actuators.

    Rules enforced:
      1. CO / Smoke fire emergency (>= 50 ppm): forced sprinkling + vents + roof open.
      2. Pump safety cutoffs (auto_cutoff_sec elapsed, low tank < 15%, or auto stop >= 68%)
         and autonomous irrigation start (is_auto=True & soil_moisture < 30%).
      3. Smart rain-harvesting roof hysteresis (open if any zone < 45%, hold until >= 64%, then seal).
      4. Autonomous climate ventilation (open > 30C or > 80% RH, close < 27.5C and < 72% RH).
      5. Photoperiod grow light scheduling (AUTO_16H / AUTO_14H).
    """
    ds = store or get_datastore()
    now = int(now_ts if now_ts is not None else time.time())
    live_all = ds.get_live_telemetry()
    actuators_all = ds.get_actuators()
    zones = {z["id"]: z for z in ds.list_zones()}

    zone_ids = list(zones.keys()) or list(live_all.keys())
    if not zone_ids:
        return {}

    hour_of_day = (now % 86400) / 3600.0
    sun_curve = max(0.0, math.sin((hour_of_day - 6.0) / 12.0 * math.pi)) if 6.0 <= hour_of_day <= 18.0 else 0.0

    # Greenhouse-wide ambient checks
    co_danger_zone: str | None = None
    max_co = 0.0
    any_rain = False
    tank_level = 100.0
    for zid in zone_ids:
        r = live_all.get(zid, {})
        co = float(r.get("co_level", 15.0))
        if co >= CO_DANGER_PPM and co > max_co:
            max_co = co
            co_danger_zone = zid
        if r.get("rain"):
            any_rain = True
        tank_level = min(tank_level, float(r.get("water_tank_level", 80.0)))

    # Rule 3 latch state (shared across roof_hatch in zone_1)
    first_roof = actuators_all.get(zone_ids[0], {}).get("roof_hatch", {})
    was_rain_watering = bool(first_roof.get("rain_watering", False))
    moistures = [float(live_all.get(z, {}).get("soil_moisture", 50.0)) for z in zone_ids]
    if not any_rain:
        next_rain_watering = False
    elif was_rain_watering:
        next_rain_watering = any(m < RAIN_TARGET_MOISTURE for m in moistures)
    else:
        next_rain_watering = any(m < RAIN_START_MOISTURE for m in moistures)

    if co_danger_zone is not None:
        _upsert_sensor_alert(ds, "alert_co_emergency", co_danger_zone, f"CO_EMERGENCY:{int(round(max_co))}", now)

    if tank_level < TANK_SAFETY_CUTOFF_PCT:
        _upsert_sensor_alert(ds, "alert_tank_low", zone_ids[0], f"TANK_LOW:{int(round(tank_level))}", now)

    for zid in zone_ids:
        if ds.mode == "firebase" and zid == "zone_1":
            continue
        reading = live_all.get(zid, {})
        zone_meta = zones.get(zid, {})
        zone_acts = actuators_all.get(zid, {})

        moisture = float(reading.get("soil_moisture", 50.0))
        temp = float(reading.get("temperature", 24.0))
        hum = float(reading.get("air_humidity", 62.0))
        lux = float(reading.get("luminosity", 4500.0))
        co = float(reading.get("co_level", 15.0))
        z_tank = float(reading.get("water_tank_level", tank_level))

        pump_cfg = dict(zone_acts.get("pump", {"state": False, "auto_cutoff_sec": 30, "is_auto": True}))
        roof_cfg = dict(zone_acts.get("roof_hatch", {"state": False, "is_auto": True}))
        vent_cfg = dict(zone_acts.get("ventilation", {"state": False, "is_auto": True}))
        led_cfg = dict(zone_acts.get("led_lights", {"state": False, "mode": "AUTO_16H", "is_auto": True}))

        pump_on = bool(pump_cfg.get("state", False))
        pump_auto = bool(pump_cfg.get("is_auto", True))
        pump_emerg = bool(pump_cfg.get("is_emergency", False))
        auto_cutoff = int(pump_cfg.get("auto_cutoff_sec", 30))
        started_at = pump_cfg.get("started_at")

        # ---- Rule 1: CO Fire Emergency overrides everything ----
        if co_danger_zone is not None:
            if z_tank >= 5.0 and (not pump_on or not pump_emerg):
                ds.update_actuator(
                    zid,
                    "pump",
                    {
                        "state": True,
                        "auto_cutoff_sec": 60,
                        "is_auto": True,
                        "is_emergency": True,
                        "started_at": now,
                    },
                )
            elif pump_on and started_at is not None and (now - int(started_at)) >= auto_cutoff:
                ds.update_actuator(
                    zid,
                    "pump",
                    {"state": False, "started_at": None, "is_emergency": False},
                )
            if not vent_cfg.get("state"):
                ds.update_actuator(zid, "ventilation", {"state": True})
            if not roof_cfg.get("state"):
                ds.update_actuator(zid, "roof_hatch", {"state": True})
            continue

        # Clear emergency flag once CO subsides below 35 ppm
        if pump_emerg and co < 35.0:
            pump_on = False
            pump_emerg = False
            ds.update_actuator(
                zid,
                "pump",
                {"state": False, "started_at": None, "is_emergency": False},
            )

        # ---- Rule 2: Pump Safety Cutoffs & Autonomous Irrigation ----
        if pump_on:
            if z_tank < TANK_SAFETY_CUTOFF_PCT:
                ds.update_actuator(
                    zid,
                    "pump",
                    {"state": False, "started_at": None, "is_emergency": False},
                )
            elif started_at is not None and (now - int(started_at)) >= auto_cutoff:
                ds.update_actuator(
                    zid,
                    "pump",
                    {"state": False, "started_at": None, "is_emergency": False},
                )
            elif pump_auto and not pump_emerg and moisture >= AUTO_IRRIGATE_STOP_MOISTURE:
                ds.update_actuator(
                    zid,
                    "pump",
                    {"state": False, "started_at": None, "is_emergency": False},
                )
            elif started_at is None:
                ds.update_actuator(zid, "pump", {"started_at": now})
        elif pump_auto and moisture < AUTO_IRRIGATE_START_MOISTURE and z_tank >= TANK_AUTO_START_MIN_PCT:
            ds.update_actuator(
                zid,
                "pump",
                {
                    "state": True,
                    "auto_cutoff_sec": 35,
                    "is_auto": True,
                    "is_emergency": False,
                    "started_at": now,
                },
            )

        # ---- Rule 3: Roof Hatch Rain-Harvesting Hysteresis ----
        roof_auto = bool(roof_cfg.get("is_auto", True))
        if roof_auto:
            desired_roof = next_rain_watering if any_rain else (temp > 28.0)
            if bool(roof_cfg.get("state", False)) != desired_roof or bool(
                roof_cfg.get("rain_watering", False)
            ) != next_rain_watering:
                ds.update_actuator(
                    zid,
                    "roof_hatch",
                    {"state": desired_roof, "rain_watering": next_rain_watering},
                )
        elif bool(roof_cfg.get("rain_watering", False)) != next_rain_watering:
            ds.update_actuator(zid, "roof_hatch", {"rain_watering": next_rain_watering})

        # ---- Rule 4: Autonomous Climate Ventilation ----
        if temp > 30.0:
            _upsert_sensor_alert(ds, "alert_heat_wave", zid, f"HEAT_WAVE:{temp:.1f}", now)
        vent_auto = bool(vent_cfg.get("is_auto", True))
        if vent_auto:
            vent_on = bool(vent_cfg.get("state", False))
            if temp > 30.0 or hum > 80.0:
                if not vent_on:
                    ds.update_actuator(zid, "ventilation", {"state": True})
            elif temp < 27.5 and hum < 72.0 and vent_on:
                ds.update_actuator(zid, "ventilation", {"state": False})

        # ---- Rule 5: Photoperiod LED Grow Lights ----
        led_mode = str(led_cfg.get("mode", "AUTO_16H"))
        led_auto = bool(led_cfg.get("is_auto", True)) and led_mode.startswith("AUTO")
        if led_auto:
            stage_key = "adult" if str(zone_meta.get("growth_stage") or "").upper() == "ADULT" else "child"
            stage_prof = (zone_meta.get("plant_profile") or {}).get(stage_key, {})
            default_hours = 16 if (zone_meta.get("growth_stage") == "CHILD" or "16" in led_mode) else 14
            target_hours = int(stage_prof.get("photoperiod_hours") or default_hours)
            desired_led = (6.0 <= hour_of_day < (6.0 + target_hours)) and (sun_curve < 0.45 or lux < 3500.0)
            if bool(led_cfg.get("state", False)) != desired_led:
                ds.update_actuator(zid, "led_lights", {"state": desired_led})

    return ds.get_actuators()


def simulate_telemetry_step(store: DataStore | None = None, now_ts: int | None = None) -> dict[str, Any]:
    """Advance simulated hardware telemetry for all greenhouse zones and run ESP32 automation."""
    ds = store or get_datastore()
    now = int(now_ts if now_ts is not None else time.time())
    live_all = ds.get_live_telemetry()
    actuators_all = ds.get_actuators()
    zones = {z["id"]: z for z in ds.list_zones()}

    hour_of_day = (now % 86400) / 3600.0
    diurnal = math.sin((hour_of_day - 6.0) / 24.0 * 2 * math.pi)
    sun_curve = max(0.0, math.sin((hour_of_day - 6.0) / 12.0 * math.pi)) if 6.0 <= hour_of_day <= 18.0 else 0.0

    first_zone = next(iter(live_all.values()), {})
    shared_rain = bool(first_zone.get("rain", False))
    if shared_rain and _rng.random() < 0.08:
        shared_rain = False
    elif not shared_rain and _rng.random() < 0.008:
        shared_rain = True

    shared_tank = float(first_zone.get("water_tank_level", 82.5))
    any_pump_active = False

    updated: dict[str, Any] = {}
    zone_ids = list(zones.keys()) or list(live_all.keys()) or ["zone_1"]

    for idx, zone_id in enumerate(zone_ids):
        if ds.mode == "firebase" and zone_id == "zone_1":
            continue
        prev = live_all.get(zone_id, {})
        zone_acts = actuators_all.get(zone_id, {})

        pump_cfg = zone_acts.get("pump", {"state": False, "auto_cutoff_sec": 30})
        roof_cfg = zone_acts.get("roof_hatch", {"state": False})
        vent_cfg = zone_acts.get("ventilation", {"state": False})
        led_cfg = zone_acts.get("led_lights", {"state": False, "mode": "AUTO_16H"})

        pump_on = bool(pump_cfg.get("state", False))
        pump_emerg = bool(pump_cfg.get("is_emergency", False))
        auto_cutoff = int(pump_cfg.get("auto_cutoff_sec", 30))
        started_at = pump_cfg.get("started_at")

        # Respect active safety cutoffs before applying tick physics
        if pump_on:
            if shared_tank < TANK_SAFETY_CUTOFF_PCT and not pump_emerg:
                pump_on = False
            elif started_at is not None and (now - int(started_at)) >= auto_cutoff:
                pump_on = False

        # Temperature (18..36 C)
        prev_temp = float(prev.get("temperature", 24.5))
        target_temp = 24.0 + diurnal * 4.5 + (idx * 0.35)
        if vent_cfg.get("state"):
            target_temp -= 2.4
        if roof_cfg.get("state") and not shared_rain:
            target_temp -= 0.9
        temp = _clamp(prev_temp + (target_temp - prev_temp) * 0.22 + _rng.uniform(-0.22, 0.22), 18.0, 36.0)

        # Air humidity (40..88 %)
        prev_hum = float(prev.get("air_humidity", 62.0))
        target_hum = 63.0 - diurnal * 8.5 + (7.5 if shared_rain else 0.0)
        if vent_cfg.get("state"):
            target_hum -= 4.0
        if pump_on:
            target_hum += 1.8
        air_humidity = _clamp(prev_hum + (target_hum - prev_hum) * 0.2 + _rng.uniform(-0.7, 0.7), 40.0, 88.0)

        # Luminosity (200..12000 Lux)
        led_on = bool(led_cfg.get("state", False))
        base_lux = 220.0 + sun_curve * 9200.0 * (0.65 if shared_rain else 1.0)
        if led_on:
            base_lux += 2400.0
        prev_lux = float(prev.get("luminosity", base_lux))
        luminosity = _clamp(prev_lux + (base_lux - prev_lux) * 0.35 + _rng.uniform(-90.0, 90.0), 200.0, 12000.0)

        # Soil moisture (18..92 %)
        prev_moisture = float(prev.get("soil_moisture", 48.0))
        if pump_on:
            any_pump_active = True
            delta_moisture = _rng.uniform(2.5, 4.0)
            shared_tank = _clamp(shared_tank - 0.6, 5.0, 100.0)
        else:
            evap = (0.15 + max(0.0, (temp - 20.0) * 0.025)) * _rng.uniform(0.8, 1.25)
            rain_gain = 2.4 if (shared_rain and roof_cfg.get("state")) else 0.0
            delta_moisture = rain_gain - evap
        soil_moisture = _clamp(prev_moisture + delta_moisture, 18.0, 92.0)

        # CO level (10..600 ppm) - emergency sprinkling clears CO faster
        prev_co = float(prev.get("co_level", 15.0))
        if pump_on and pump_emerg and prev_co > 20.0:
            co_level = _clamp(prev_co - 28.0, 14.0, 600.0)
        else:
            co_drift = (16.0 - prev_co) * 0.25 + _rng.uniform(-1.5, 1.5)
            co_level = _clamp(prev_co + co_drift, 10.0, 600.0)

        zone_name = zones.get(zone_id, {}).get("name", zone_id)
        if ds.mode == "firebase":
            payload = format_esp_telemetry_payload(
                zone_id,
                zone_name,
                temperature=temp,
                air_humidity=air_humidity,
                soil_moisture=soil_moisture,
                luminosity=luminosity,
                co_level=co_level,
                rain=shared_rain,
                zone_acts=zone_acts,
                now_sec=now,
            )
        else:
            payload = {
                "soil_moisture": round(soil_moisture, 2),
                "temperature": round(temp, 2),
                "air_humidity": round(air_humidity, 2),
                "luminosity": round(luminosity, 1),
                "water_tank_level": round(shared_tank, 2),
                "co_level": round(co_level, 1),
                "rain": shared_rain,
                "last_updated": now,
            }
        ds.set_live_telemetry(zone_id, payload)
        updated[zone_id] = payload

    # Replenish rainwater tank during rain if not pumping
    if shared_rain and not any_pump_active and shared_tank < 100.0:
        shared_tank = _clamp(shared_tank + 0.5, 5.0, 100.0)
        if ds.mode != "firebase":
            for zone_id, payload in updated.items():
                payload["water_tank_level"] = round(shared_tank, 2)
                ds.set_live_telemetry(zone_id, payload)

    # Evaluate ESP32 autonomous actuator rules on updated telemetry
    evaluate_esp32_automation(store=ds, now_ts=now)

    return updated

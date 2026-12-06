"""Dual-mode Firebase Admin SDK + Local Simulator DataStore facade."""

from __future__ import annotations

import copy
import hashlib
import hmac
import json
import logging
import math
import os
import random
import threading
import time
import uuid
from pathlib import Path
from typing import Any

from app.core.config import Settings, get_settings
from app.core.postgres_history import PostgresHistory

logger = logging.getLogger(__name__)

try:
    import firebase_admin
    from firebase_admin import auth as fb_auth
    from firebase_admin import credentials as fb_credentials
    from firebase_admin import db as fb_rtdb
    from firebase_admin import firestore as fb_firestore
    from google.cloud.firestore_v1.base_query import FieldFilter
except Exception:  # pragma: no cover - optional runtime safeguard
    firebase_admin = None
    fb_auth = None
    fb_credentials = None
    fb_rtdb = None
    fb_firestore = None
    FieldFilter = None


def _hash_password(password: str, salt: str | None = None) -> str:
    salt_val = salt or uuid.uuid4().hex[:16]
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt_val.encode("utf-8"), 120000).hex()
    return f"{salt_val}${digest}"


def verify_password(password: str, stored_hash: str) -> bool:
    """Verify a plaintext password against a salted PBKDF2-SHA256 hash."""
    if "$" not in stored_hash:
        return False
    salt_val, _ = stored_hash.split("$", 1)
    expected = _hash_password(password, salt=salt_val)
    return hmac.compare_digest(expected, stored_hash)


def _to_unix_timestamp(value: Any) -> int:
    """Normalize int/float/Firestore Timestamp objects to Unix epoch seconds."""
    if isinstance(value, (int, float)):
        return int(value)
    if hasattr(value, "timestamp"):
        return int(value.timestamp())
    return 0


def _strip_secret_fields(user_doc: dict[str, Any]) -> dict[str, Any]:
    clean = dict(user_doc)
    clean.pop("password_hash", None)
    if "created_at" in clean:
        clean["created_at"] = _to_unix_timestamp(clean["created_at"])
    return clean


def _chat_metadata(
    conversation: dict[str, Any],
    suggestions: list[str] | None,
    context_summary: dict[str, Any] | None,
    previously_shown: list[str] | None,
) -> dict[str, Any]:
    update: dict[str, Any] = {}
    if suggestions is not None:
        seen = [
            *conversation.get("suggestion_history", []),
            *conversation.get("suggestions", []),
            *(item[:80] for item in (previously_shown or [])),
            *suggestions,
        ]
        update["suggestions"] = list(suggestions)
        update["suggestion_history"] = list(dict.fromkeys(seen))
    if context_summary and context_summary["covered_messages"] > (
        conversation.get("context_summary") or {}
    ).get("covered_messages", 0):
        update["context_summary"] = context_summary
    return update


def _build_seed_state(settings: Settings) -> dict[str, Any]:
    now = int(time.time())
    zones = {
        "zone_1": {
            "id": "zone_1",
            "name": "Zone A — Tomates",
            "location": "Serre Chott Mariem • Travée Nord",
            "species": "Tomate (Solanum lycopersicum)",
            "growth_stage": "ADULT",
            "plant_count": 12,
            "created_at": now - 86400 * 30,
        },
        "zone_2": {
            "id": "zone_2",
            "name": "Zone B — Basilic",
            "location": "Serre Chott Mariem • Travée Est",
            "species": "Basilic (Ocimum basilicum)",
            "growth_stage": "CHILD",
            "plant_count": 18,
            "created_at": now - 86400 * 14,
        },
        "zone_3": {
            "id": "zone_3",
            "name": "Zone C — Laitue",
            "location": "Serre Chott Mariem • Travée Ouest",
            "species": "Laitue (Lactuca sativa)",
            "growth_stage": "CHILD",
            "plant_count": 24,
            "created_at": now - 86400 * 12,
        },
        "zone_4": {
            "id": "zone_4",
            "name": "Zone D — Fraises",
            "location": "Serre Chott Mariem • Travée Sud",
            "species": "Fraise (Fragaria × ananassa)",
            "growth_stage": "ADULT",
            "plant_count": 9,
            "created_at": now - 86400 * 45,
        },
    }

    plants = {
        "plant_01": {
            "id": "plant_01",
            "zone_id": "zone_1",
            "name": "Tomate Coeur de Boeuf #1",
            "species": "Tomato",
            "growth_stage": "ADULT",
            "planted_at": now - 86400 * 30,
        },
        "plant_04": {
            "id": "plant_04",
            "zone_id": "zone_1",
            "name": "Tomate Roma #4",
            "species": "Tomato",
            "growth_stage": "ADULT",
            "planted_at": now - 86400 * 28,
        },
        "plant_09": {
            "id": "plant_09",
            "zone_id": "zone_1",
            "name": "Tomate Cerise #9",
            "species": "Tomato",
            "growth_stage": "ADULT",
            "planted_at": now - 86400 * 25,
        },
        "plant_15": {
            "id": "plant_15",
            "zone_id": "zone_2",
            "name": "Basilic Genovese #3",
            "species": "Basil",
            "growth_stage": "CHILD",
            "planted_at": now - 86400 * 14,
        },
        "plant_21": {
            "id": "plant_21",
            "zone_id": "zone_3",
            "name": "Laitue Batavia #7",
            "species": "Lettuce",
            "growth_stage": "CHILD",
            "planted_at": now - 86400 * 12,
        },
        "plant_30": {
            "id": "plant_30",
            "zone_id": "zone_4",
            "name": "Fraise Gariguette #2",
            "species": "Strawberry",
            "growth_stage": "ADULT",
            "planted_at": now - 86400 * 45,
        },
    }

    live_telemetry = {
        "zone_1": {
            "soil_moisture": 45.2,
            "temperature": 24.8,
            "air_humidity": 62.0,
            "luminosity": 4500.0,
            "water_tank_level": 82.5,
            "co_level": 15.0,
            "rain": False,
            "last_updated": now,
        },
        "zone_2": {
            "soil_moisture": 33.4,
            "temperature": 25.4,
            "air_humidity": 59.5,
            "luminosity": 5100.0,
            "water_tank_level": 82.5,
            "co_level": 16.0,
            "rain": False,
            "last_updated": now,
        },
        "zone_3": {
            "soil_moisture": 65.8,
            "temperature": 23.2,
            "air_humidity": 67.0,
            "luminosity": 3950.0,
            "water_tank_level": 82.5,
            "co_level": 14.0,
            "rain": False,
            "last_updated": now,
        },
        "zone_4": {
            "soil_moisture": 51.0,
            "temperature": 24.1,
            "air_humidity": 63.8,
            "luminosity": 4800.0,
            "water_tank_level": 82.5,
            "co_level": 15.5,
            "rain": False,
            "last_updated": now,
        },
    }

    actuators = {
        "zone_1": {
            "pump": {"state": False, "auto_cutoff_sec": 30, "is_auto": True, "is_emergency": False},
            "roof_hatch": {"state": False, "is_auto": True, "rain_watering": False},
            "ventilation": {"state": False, "is_auto": True},
            "led_lights": {"state": False, "mode": "AUTO_14H", "is_auto": True},
        },
        "zone_2": {
            "pump": {"state": False, "auto_cutoff_sec": 30, "is_auto": True, "is_emergency": False},
            "roof_hatch": {"state": False, "is_auto": True, "rain_watering": False},
            "ventilation": {"state": False, "is_auto": True},
            "led_lights": {"state": True, "mode": "AUTO_16H", "is_auto": True},
        },
        "zone_3": {
            "pump": {"state": False, "auto_cutoff_sec": 30, "is_auto": True, "is_emergency": False},
            "roof_hatch": {"state": False, "is_auto": True, "rain_watering": False},
            "ventilation": {"state": False, "is_auto": True},
            "led_lights": {"state": True, "mode": "AUTO_16H", "is_auto": True},
        },
        "zone_4": {
            "pump": {"state": False, "auto_cutoff_sec": 30, "is_auto": True, "is_emergency": False},
            "roof_hatch": {"state": False, "is_auto": True, "rain_watering": False},
            "ventilation": {"state": False, "is_auto": True},
            "led_lights": {"state": False, "mode": "AUTO_14H", "is_auto": True},
        },
    }

    active_anomalies = {
        "alert_101": {
            "zone_id": "zone_1",
            "plant_id": "plant_04",
            "anomaly_type": "Tomato_blight_leaf (Mildiou)",
            "confidence": 0.94,
            "timestamp": now - 1400,
            "acknowledged": False,
        },
        "alert_102": {
            "zone_id": "zone_1",
            "plant_id": "plant_09",
            "anomaly_type": "Tomato_Brown_Spots",
            "confidence": 0.87,
            "timestamp": now - 4200,
            "acknowledged": False,
        },
    }

    users = {
        "uid_admin_01": {
            "uid": "uid_admin_01",
            "email": settings.DEMO_ADMIN_EMAIL,
            "name": "Amira Ben Salah",
            "role": "admin",
            "status": "active",
            "created_at": now - 86400 * 60,
            "password_hash": _hash_password(settings.DEMO_ADMIN_PASSWORD),
        },
        "uid_user_01": {
            "uid": "uid_user_01",
            "email": "exploitant@greencare.tn",
            "name": "Youssef Trabelsi",
            "role": "user",
            "status": "active",
            "created_at": now - 86400 * 25,
            "password_hash": _hash_password("Exploitant2026!"),
        },
        "uid_user_02": {
            "uid": "uid_user_02",
            "email": "technicien@greencare.tn",
            "name": "Sami Gharbi",
            "role": "user",
            "status": "suspended",
            "created_at": now - 86400 * 10,
            "password_hash": _hash_password("Tech2026!"),
        },
    }

    rng = random.Random(42)
    telemetry_history: list[dict[str, Any]] = []
    # Seed 48 hours of 15-minute historical records across all 4 zones (192 pts/zone)
    steps = 48 * 4
    zone_baselines = {
        "zone_1": (50.0, 24.5, 62.0, 5200.0),
        "zone_2": (40.0, 25.2, 58.0, 5600.0),
        "zone_3": (64.0, 23.0, 68.0, 4400.0),
        "zone_4": (53.0, 24.0, 64.0, 5000.0),
    }
    for step in range(steps, 0, -1):
        ts = now - step * 900
        hour_of_day = ((ts % 86400) / 3600.0)
        diurnal = math.sin((hour_of_day - 6.0) / 24.0 * 2 * math.pi)
        sun_factor = max(0.0, math.sin((hour_of_day - 6.0) / 12.0 * math.pi)) if 6 <= hour_of_day <= 18 else 0.0
        for z_idx, (zid, (m_base, t_base, h_base, lux_peak)) in enumerate(zone_baselines.items()):
            moisture = max(25.0, min(80.0, m_base - (step % 16) * 0.45 + rng.uniform(-1.1, 1.1)))
            temp = max(18.0, min(34.0, t_base + diurnal * 4.2 + rng.uniform(-0.4, 0.4)))
            humidity = max(40.0, min(85.0, h_base - diurnal * 8.0 + rng.uniform(-1.5, 1.5)))
            luminosity = max(200.0, min(12000.0, 250.0 + sun_factor * lux_peak + rng.uniform(-120, 120)))
            tank_level = max(45.0, min(98.0, 88.0 - (steps - step) * 0.03 + z_idx * 0.2))
            co_level = max(10.0, min(40.0, 15.0 + rng.uniform(-2.0, 3.0)))
            telemetry_history.append(
                {
                    "id": f"hist_{zid}_{ts}",
                    "zone_id": zid,
                    "timestamp": ts,
                    "soil_moisture": round(moisture, 2),
                    "temperature": round(temp, 2),
                    "air_humidity": round(humidity, 2),
                    "luminosity": round(luminosity, 1),
                    "water_tank_level": round(tank_level, 2),
                    "co_level": round(co_level, 1),
                    "rain": False,
                }
            )

    anomaly_logs = [
        {
            "id": "log_901",
            "zone_id": "zone_1",
            "plant_id": "plant_04",
            "anomaly_type": "Tomato_blight_leaf (Mildiou)",
            "confidence": 0.94,
            "timestamp": now - 1400,
            "user_action_taken": "PENDING_REVIEW",
        },
        {
            "id": "log_902",
            "zone_id": "zone_1",
            "plant_id": "plant_09",
            "anomaly_type": "Tomato_Brown_Spots",
            "confidence": 0.87,
            "timestamp": now - 4200,
            "user_action_taken": "PENDING_REVIEW",
        },
        {
            "id": "log_900",
            "zone_id": "zone_2",
            "plant_id": "plant_15",
            "anomaly_type": "Corn_Mildew",
            "confidence": 0.81,
            "timestamp": now - 86400,
            "user_action_taken": "VENTILATION_INCREASED_AND_PRUNED",
        },
    ]

    return {
        "rtdb": {
            "live_telemetry": live_telemetry,
            "actuators": actuators,
            "alerts": {"active_anomalies": active_anomalies},
        },
        "firestore": {
            "users": users,
            "zones": zones,
            "plants": plants,
            "telemetry_history": telemetry_history,
            "anomaly_logs": anomaly_logs,
            "chat_conversations": {},
        },
    }


SOIL_RAW_MAX = 4095.0
SOIL_DRY_RAW_THRESHOLD = 2800.0


def raw_soil_to_moisture_percent(raw_value: float) -> float:
    """Convert ESP32 12-bit ADC soil reading (0=wet, 4095=dry) to moisture % (0-100)."""
    clamped = max(0.0, min(SOIL_RAW_MAX, float(raw_value)))
    return round((1.0 - (clamped / SOIL_RAW_MAX)) * 100.0, 2)


def raw_soil_to_status(raw_value: float) -> str:
    """Classify ESP32 raw soil ADC reading into 'Dry' or 'Wet'."""
    return "Dry" if float(raw_value) > SOIL_DRY_RAW_THRESHOLD else "Wet"


def moisture_percent_to_raw_soil(moisture_pct: float) -> int:
    """Convert soil moisture % (0-100) to equivalent ESP32 12-bit ADC reading (0-4095)."""
    clamped = max(0.0, min(100.0, float(moisture_pct)))
    return int(round((1.0 - (clamped / 100.0)) * SOIL_RAW_MAX))


def _normalize_live_reading(raw: Any) -> dict[str, Any]:
    """Normalize either flat telemetry or ESP32 nested telemetry into flat fields."""
    if not isinstance(raw, dict):
        return {}
    if "live" in raw and isinstance(raw["live"], dict):
        raw = raw["live"]
    sensors = raw.get("sensors")
    if not isinstance(sensors, dict):
        out = dict(raw)
        if out.get("soil_moisture_raw") is not None:
            raw_val = float(out["soil_moisture_raw"])
            out["soil_moisture"] = raw_soil_to_moisture_percent(raw_val)
            out["soil_status"] = raw_soil_to_status(raw_val)
        elif not out.get("soil_status") and out.get("soil_moisture") is not None:
            out["soil_status"] = "Dry" if float(out["soil_moisture"]) < 45.0 else "Wet"
        lu = out.get("last_updated", 0)
        if isinstance(lu, (int, float)) and lu > 10**12:
            out["last_updated"] = int(lu // 1000)
        return out

    raw_soil = sensors.get("soil_moisture_raw")
    soil_raw_int: int | None = None
    if raw_soil is not None:
        soil_raw_val = float(raw_soil)
        soil_raw_int = int(round(max(0.0, min(SOIL_RAW_MAX, soil_raw_val))))
        soil_m = raw_soil_to_moisture_percent(soil_raw_val)
        soil_status = raw_soil_to_status(soil_raw_val)
    else:
        soil_status_raw = str(sensors.get("soil_status", "")).strip()
        if soil_status_raw:
            soil_status = "Dry" if "dry" in soil_status_raw.lower() else "Wet"
            soil_m = float(sensors.get("soil_moisture_percent", 20.0 if soil_status == "Dry" else 75.0))
        else:
            soil_m = float(sensors.get("soil_moisture_percent", 50.0))
            soil_status = "Dry" if soil_m < 45.0 else "Wet"

    temp = float(sensors.get("temperature_c", 0.0))
    hum = float(sensors.get("humidity_percent", 0.0))
    rain_status = str(sensors.get("rain_status", "No Rain"))
    rain_str = rain_status.lower()
    rain = "no" not in rain_str and "rain" in rain_str
    gas_status = str(sensors.get("gas_status", "Clean Air"))
    gas_str = gas_status.lower()
    co_level = 16.0 if "clean" in gas_str else 180.0
    light_status = str(sensors.get("light_status", "Bright"))
    light_str = light_status.lower()
    if "bright" in light_str:
        lux = 6500.0
    elif "dim" in light_str or "mod" in light_str:
        lux = 2200.0
    else:
        lux = 300.0

    lu = raw.get("last_updated", 0)
    last_updated_sec = int(lu // 1000) if isinstance(lu, (int, float)) and lu > 10**12 else int(lu or 0)

    return {
        **raw,
        "soil_status": soil_status,
        "rain_status": rain_status,
        "gas_status": gas_status,
        "light_status": light_status,
        "soil_moisture": soil_m,
        **({"soil_moisture_raw": soil_raw_int} if soil_raw_int is not None else {}),
        "temperature": temp,
        "air_humidity": hum,
        "luminosity": float(raw.get("luminosity", lux)),
        "water_tank_level": float(raw.get("water_tank_level", 80.0)),
        "co_level": float(raw.get("co_level", co_level)),
        "rain": rain,
        "last_updated": last_updated_sec,
    }


def _esp_actuators_from_zone_acts(zone_acts: dict[str, Any] | None) -> dict[str, str]:
    acts = zone_acts or {}
    pump_on = bool(acts.get("pump", {}).get("state", False))
    fan_on = bool(acts.get("ventilation", {}).get("state", False))
    light_on = bool(acts.get("led_lights", {}).get("state", False))
    roof_open = bool(acts.get("roof_hatch", {}).get("state", False))
    return {
        "pump": "ON" if pump_on else "OFF",
        "fan": "ON" if fan_on else "OFF",
        "light": "ON" if light_on else "OFF",
        "rain_shelter": "Open" if roof_open else "Closed",
    }


_ACTUATOR_TO_ESP_KEY = {
    "pump": "pump",
    "ventilation": "fan",
    "led_lights": "light",
    "roof_hatch": "rain_shelter",
}
_DEFAULT_ACTUATOR_MODES = {
    "pump": "AUTO",
    "fan": "AUTO",
    "light": "AUTO",
    "rain_shelter": "AUTO",
}


def _zone_acts_from_esp(
    esp_acts: dict[str, Any] | None,
    modes: dict[str, Any] | None = None,
    meta: dict[str, dict[str, Any]] | None = None,
) -> dict[str, Any]:
    acts = esp_acts or {}
    md = modes or {}
    m = meta or {}
    pump_state = str(acts.get("pump", "OFF")).upper() == "ON"
    fan_state = str(acts.get("fan", "OFF")).upper() == "ON"
    light_state = str(acts.get("light", "OFF")).upper() == "ON"
    shelter_open = str(acts.get("rain_shelter", "Closed")).strip().lower().startswith("open")

    pump_auto = str(md.get("pump", "AUTO")).upper() != "MANUAL"
    roof_auto = str(md.get("rain_shelter", "AUTO")).upper() != "MANUAL"
    vent_auto = str(md.get("fan", "AUTO")).upper() != "MANUAL"
    led_auto = str(md.get("light", "AUTO")).upper() != "MANUAL"
    led_meta_mode = m.get("led_lights", {}).get("mode")
    led_mode = "MANUAL" if not led_auto else (led_meta_mode if led_meta_mode and str(led_meta_mode).startswith("AUTO") else "AUTO_16H")

    return {
        "pump": {"auto_cutoff_sec": 30, "started_at": None, **m.get("pump", {}), "state": pump_state, "is_auto": pump_auto},
        "roof_hatch": {**m.get("roof_hatch", {}), "state": shelter_open, "is_auto": roof_auto},
        "ventilation": {**m.get("ventilation", {}), "state": fan_state, "is_auto": vent_auto},
        "led_lights": {**m.get("led_lights", {}), "mode": led_mode, "state": light_state, "is_auto": led_auto},
    }


def format_esp_telemetry_payload(
    zone_id: str,
    zone_name: str,
    *,
    temperature: float,
    air_humidity: float,
    soil_moisture: float,
    luminosity: float,
    co_level: float,
    rain: bool,
    zone_acts: dict[str, Any] | None = None,
    now_sec: int | None = None,
) -> dict[str, Any]:
    """Build the ESP32-compatible RTDB /greencare/zones/{zone_id}/live payload."""
    ts_ms = int((now_sec if now_sec is not None else time.time()) * 1000)

    soil_status = "Dry" if soil_moisture < 45.0 else "Wet"

    if luminosity >= 4000.0:
        light_status = "Bright"
    elif luminosity >= 1000.0:
        light_status = "Dim"
    else:
        light_status = "Dark"

    return {
        "zone_id": zone_id,
        "zone_name": zone_name,
        "sensors": {
            "temperature_c": round(temperature, 1),
            "humidity_percent": round(air_humidity, 1),
            "soil_moisture_raw": moisture_percent_to_raw_soil(soil_moisture),
            "soil_status": soil_status,
            "rain_status": "Rain" if rain else "No Rain",
            "gas_status": "Gas Detected" if co_level >= 100.0 else "Clean Air",
            "light_status": light_status,
        },
        "actuators": _esp_actuators_from_zone_acts(zone_acts),
        "last_updated": ts_ms,
    }


class DataStore:
    """Unified persistence layer supporting Firebase Admin SDK and local simulator store."""

    def __init__(self, settings: Settings | None = None, local_store_path: Path | None = None) -> None:
        self.settings = settings or get_settings()
        self._lock = threading.RLock()
        self._local_path = local_store_path or Path(self.settings.LOCAL_STORE_PATH)
        self._firebase_ready = False
        self._fs_client: Any = None
        self._state: dict[str, Any] = {}
        self._actuator_meta: dict[str, dict[str, dict[str, Any]]] = {}
        conninfo = self.settings.history_conninfo
        self._history = PostgresHistory(conninfo) if conninfo else None
        if self._history:
            self._history.initialize()

        if self.settings.firebase_enabled:
            self._init_firebase()
            if self._history is None and self._firebase_ready:
                self._load_or_seed_local()
        else:
            self._load_or_seed_local()
        self.ensure_plant_profiles_seeded()

    @property
    def mode(self) -> str:
        return "firebase" if self._firebase_ready else "local_simulator"

    @property
    def history_storage(self) -> str:
        return "postgresql" if self._history else "local_json"

    def _init_firebase(self) -> None:
        if firebase_admin is None:  # pragma: no cover
            raise RuntimeError("firebase-admin package is not installed")
        if not firebase_admin._apps:
            cred_path = self.settings.resolved_firebase_credentials_path
            if not cred_path:
                raise RuntimeError(f"Firebase credentials file not found: {self.settings.FIREBASE_CREDENTIALS_PATH}")
            cred = fb_credentials.Certificate(str(cred_path))
            firebase_admin.initialize_app(
                cred,
                {"databaseURL": self.settings.FIREBASE_DATABASE_URL},
            )
        try:
            self._fs_client = fb_firestore.client()
            self._firebase_ready = True
            self._ensure_firebase_seeded()
        except Exception as exc:
            logger.warning(
                "Firebase data store unavailable (%s); falling back to local store %s",
                exc,
                self._local_path,
            )
            self._firebase_ready = False
            self._fs_client = None
            self._load_or_seed_local()

    def _ensure_firebase_seeded(self) -> None:
        """Populate baseline /greencare/zones/{zone_id}/live in RTDB if empty (Firestore holds users only)."""
        seed = _build_seed_state(self.settings)
        greencare_ref = fb_rtdb.reference("greencare")
        zones_ref = greencare_ref.child("zones")
        if zones_ref.get() is None:
            for zid, zdoc in seed["firestore"]["zones"].items():
                tel = seed["rtdb"]["live_telemetry"].get(zid, {})
                acts = seed["rtdb"]["actuators"].get(zid, {})
                live_payload = format_esp_telemetry_payload(
                    zid,
                    "Zone 1" if zid == "zone_1" else zdoc.get("name", zid),
                    temperature=float(tel.get("temperature", 24.5)),
                    air_humidity=float(tel.get("air_humidity", 58.0)),
                    soil_moisture=float(tel.get("soil_moisture", 48.0)),
                    luminosity=float(tel.get("luminosity", 5000.0)),
                    co_level=float(tel.get("co_level", 16.0)),
                    rain=bool(tel.get("rain", False)),
                    zone_acts=acts,
                )
                zones_ref.child(zid).set({
                    "id": zid,
                    "name": zdoc.get("name", zid),
                    "location": zdoc.get("location", "Serre Chott Mariem"),
                    "species": zdoc.get("species", "Tomato"),
                    "growth_stage": zdoc.get("growth_stage", "CHILD"),
                    "plant_count": zdoc.get("plant_count", 10),
                    "is_active": True,
                    "live": live_payload,
                    "actuator_modes": dict(_DEFAULT_ACTUATOR_MODES),
                })

    def _load_or_seed_local(self) -> None:
        with self._lock:
            if self._local_path.is_file():
                try:
                    raw = json.loads(self._local_path.read_text(encoding="utf-8"))
                    if isinstance(raw, dict) and "rtdb" in raw and "firestore" in raw:
                        self._state = raw
                        return
                except Exception:
                    pass
            self._state = _build_seed_state(self.settings)
            self._persist_local()

    def _persist_local(self) -> None:
        self._local_path.parent.mkdir(parents=True, exist_ok=True)
        tmp_path = self._local_path.with_suffix(".tmp")
        tmp_path.write_text(json.dumps(self._state, indent=2), encoding="utf-8")
        os.replace(tmp_path, self._local_path)

    def reset_local_state(self) -> None:
        """Reset local simulator state to deterministic seed values (useful for tests)."""
        with self._lock:
            self._state = _build_seed_state(self.settings)
            self._persist_local()
        self.ensure_plant_profiles_seeded()

    # ------------------------------------------------------------------ RTDB

    def get_live_telemetry(self, zone_id: str | None = None) -> dict[str, Any]:
        if self._firebase_ready:
            if zone_id:
                raw = fb_rtdb.reference(f"greencare/zones/{zone_id}/live").get() or {}
                return _normalize_live_reading(raw)
            raw_zones = fb_rtdb.reference("greencare/zones").get() or {}
            if not isinstance(raw_zones, dict):
                return {}
            return {
                zid: _normalize_live_reading(zdoc.get("live") or zdoc)
                for zid, zdoc in raw_zones.items()
                if isinstance(zdoc, dict)
            }
        with self._lock:
            data = self._state["rtdb"]["live_telemetry"]
            if zone_id:
                return _normalize_live_reading(copy.deepcopy(data.get(zone_id, {})))
            return {zid: _normalize_live_reading(copy.deepcopy(val)) for zid, val in data.items()}

    def set_live_telemetry(self, zone_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        if self._firebase_ready:
            if "sensors" in payload and "actuators" in payload:
                live_payload = copy.deepcopy(payload)
            else:
                zone_meta = self.get_zone(zone_id) or {}
                zone_acts = self.get_actuators(zone_id)
                lu = payload.get("last_updated")
                now_sec = int(lu // 1000) if isinstance(lu, (int, float)) and lu > 10**12 else (int(lu) if lu else None)
                live_payload = format_esp_telemetry_payload(
                    zone_id,
                    zone_meta.get("name", zone_id),
                    temperature=float(payload.get("temperature", 24.0)),
                    air_humidity=float(payload.get("air_humidity", 60.0)),
                    soil_moisture=float(payload.get("soil_moisture", 50.0)),
                    luminosity=float(payload.get("luminosity", 5000.0)),
                    co_level=float(payload.get("co_level", 16.0)),
                    rain=bool(payload.get("rain", False)),
                    zone_acts=zone_acts,
                    now_sec=now_sec,
                )
            live_ref = fb_rtdb.reference(f"greencare/zones/{zone_id}/live")
            if "sensors" in payload and "actuators" in payload and isinstance(live_ref.child("actuators").get(), dict):
                live_ref.update(
                    {
                        "zone_id": live_payload["zone_id"],
                        "zone_name": live_payload["zone_name"],
                        "sensors": live_payload["sensors"],
                        "last_updated": live_payload["last_updated"],
                    }
                )
            else:
                live_ref.set(live_payload)
            return copy.deepcopy(live_payload)
        with self._lock:
            self._state["rtdb"]["live_telemetry"][zone_id] = copy.deepcopy(payload)
            self._persist_local()
            return copy.deepcopy(payload)

    def get_actuators(self, zone_id: str | None = None) -> dict[str, Any]:
        if self._firebase_ready:
            if zone_id:
                zdoc = fb_rtdb.reference(f"greencare/zones/{zone_id}").get() or {}
                live = zdoc.get("live") if isinstance(zdoc, dict) and isinstance(zdoc.get("live"), dict) else {}
                esp_acts = live.get("actuators") if isinstance(live.get("actuators"), dict) else {}
                modes = zdoc.get("actuator_modes") if isinstance(zdoc, dict) and isinstance(zdoc.get("actuator_modes"), dict) else {}
                with self._lock:
                    meta = copy.deepcopy(self._actuator_meta.get(zone_id, {}))
                return _zone_acts_from_esp(esp_acts, modes=modes, meta=meta)
            raw_zones = fb_rtdb.reference("greencare/zones").get() or {}
            if not isinstance(raw_zones, dict):
                return {}
            result: dict[str, Any] = {}
            with self._lock:
                for zid, zdoc in raw_zones.items():
                    if not isinstance(zdoc, dict):
                        continue
                    live = zdoc.get("live") if isinstance(zdoc.get("live"), dict) else {}
                    esp_acts = live.get("actuators") if isinstance(live.get("actuators"), dict) else {}
                    modes = zdoc.get("actuator_modes") if isinstance(zdoc.get("actuator_modes"), dict) else {}
                    result[zid] = _zone_acts_from_esp(esp_acts, modes=modes, meta=copy.deepcopy(self._actuator_meta.get(zid, {})))
            return result
        with self._lock:
            data = self._state["rtdb"]["actuators"]
            if zone_id:
                return copy.deepcopy(data.get(zone_id, {}))
            return copy.deepcopy(data)

    def update_actuator(self, zone_id: str, actuator_name: str, payload: dict[str, Any]) -> dict[str, Any]:
        if self._firebase_ready:
            with self._lock:
                zone_meta = self._actuator_meta.setdefault(zone_id, {})
                act_meta = zone_meta.setdefault(actuator_name, {})
                act_meta.update(payload)

            esp_key = _ACTUATOR_TO_ESP_KEY.get(actuator_name)
            next_is_auto: bool | None = None
            if "is_auto" in payload and payload["is_auto"] is not None:
                next_is_auto = bool(payload["is_auto"])
            elif actuator_name == "led_lights" and "mode" in payload and payload["mode"] is not None:
                next_is_auto = not str(payload["mode"]).upper().startswith("MANUAL")

            if "state" in payload and payload["state"] is not None:
                state_val = bool(payload["state"])
                esp_val_map = {
                    "pump": "ON" if state_val else "OFF",
                    "ventilation": "ON" if state_val else "OFF",
                    "led_lights": "ON" if state_val else "OFF",
                    "roof_hatch": "Open" if state_val else "Closed",
                }
                if esp_key and actuator_name in esp_val_map:
                    fb_rtdb.reference(f"greencare/zones/{zone_id}/live/actuators").update(
                        {esp_key: esp_val_map[actuator_name]}
                    )
                    fb_rtdb.reference(f"greencare/zones/{zone_id}/live/last_updated").set(int(time.time() * 1000))

            if esp_key and next_is_auto is not None:
                fb_rtdb.reference(f"greencare/zones/{zone_id}/actuator_modes").update(
                    {esp_key: "AUTO" if next_is_auto else "MANUAL"}
                )
            return self.get_actuators(zone_id).get(actuator_name, payload)
        with self._lock:
            zone_acts = self._state["rtdb"]["actuators"].setdefault(zone_id, {})
            current = zone_acts.setdefault(actuator_name, {})
            current.update(payload)
            self._persist_local()
            return copy.deepcopy(current)

    def get_active_anomalies(self) -> dict[str, Any]:
        if self._firebase_ready and self._history:
            return self._history.get_active_anomalies()
        with self._lock:
            return copy.deepcopy(self._state.get("rtdb", {}).get("alerts", {}).get("active_anomalies", {}))

    def upsert_active_anomaly(self, alert_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        if self._firebase_ready and self._history:
            self._history.upsert_active_anomaly(alert_id, payload)
            return copy.deepcopy(payload)
        with self._lock:
            alerts = self._state.setdefault("rtdb", {}).setdefault("alerts", {}).setdefault("active_anomalies", {})
            alerts[alert_id] = copy.deepcopy(payload)
            self._persist_local()
            return copy.deepcopy(payload)

    def acknowledge_anomaly(self, alert_id: str, user_action: str = "ACKNOWLEDGED_BY_ADMIN") -> dict[str, Any] | None:
        if self._firebase_ready and self._history:
            current = self._history.get_active_anomaly(alert_id)
            if not current:
                return None
            current["acknowledged"] = True
            self._history.upsert_active_anomaly(alert_id, current)
            self._history.append_anomaly_log(
                {
                    "id": f"log_{uuid.uuid4().hex[:8]}",
                    "zone_id": current.get("zone_id"),
                    "plant_id": current.get("plant_id"),
                    "anomaly_type": current.get("anomaly_type"),
                    "confidence": current.get("confidence"),
                    "timestamp": int(time.time()),
                    "user_action_taken": user_action,
                }
            )
            return current

        with self._lock:
            alerts = self._state["rtdb"]["alerts"]["active_anomalies"]
            if alert_id not in alerts:
                return None
            alerts[alert_id]["acknowledged"] = True
            alert_copy = copy.deepcopy(alerts[alert_id])
            matched_log = False
            for log_doc in self._state["firestore"]["anomaly_logs"]:
                if (
                    log_doc.get("zone_id") == alert_copy.get("zone_id")
                    and log_doc.get("plant_id") == alert_copy.get("plant_id")
                    and log_doc.get("anomaly_type") == alert_copy.get("anomaly_type")
                ):
                    log_doc["user_action_taken"] = user_action
                    matched_log = True
            if not matched_log:
                self._state["firestore"]["anomaly_logs"].insert(
                    0,
                    {
                        "id": f"log_{uuid.uuid4().hex[:8]}",
                        "zone_id": alert_copy.get("zone_id"),
                        "plant_id": alert_copy.get("plant_id"),
                        "anomaly_type": alert_copy.get("anomaly_type"),
                        "confidence": alert_copy.get("confidence"),
                        "timestamp": int(time.time()),
                        "user_action_taken": user_action,
                    },
                )
            self._persist_local()
            return alert_copy

    # --------------------------------------------------------------- Firestore

    @staticmethod
    def _normalize_zone_meta(
        zone_id: str,
        raw: dict[str, Any],
        plant_profile: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        from app.services.plant_catalog import resolve_plant_name

        live = raw.get("live") if isinstance(raw.get("live"), dict) else {}
        created_raw = raw.get("created_at") or live.get("last_updated") or int(time.time())
        created_sec = int(created_raw // 1000) if isinstance(created_raw, (int, float)) and created_raw > 10**12 else int(created_raw or time.time())
        raw_species = str(raw.get("species") or "").strip()
        species_display = resolve_plant_name(raw_species) if raw_species else "Tomato"
        raw_count = raw.get("plant_count")
        try:
            plant_count = max(1, int(raw_count)) if raw_count is not None else 10
        except (TypeError, ValueError):
            plant_count = 10
        stage = str(raw.get("growth_stage") or "CHILD").strip().upper()
        if stage not in ("CHILD", "ADULT"):
            stage = "CHILD"

        out = {
            "id": raw.get("id") or live.get("zone_id") or zone_id,
            "name": raw.get("name") or live.get("zone_name") or zone_id,
            "location": raw.get("location") or raw.get("description") or "Serre Chott Mariem",
            "species": raw_species or species_display,
            "species_name": species_display,
            "growth_stage": stage,
            "plant_count": plant_count,
            "created_at": created_sec,
            "is_active": raw.get("is_active", True),
        }
        if plant_profile is not None:
            out["plant_profile"] = plant_profile
        return out

    def _profiles_map(self) -> dict[str, dict[str, Any]]:
        profiles = self.list_plant_profiles()
        return {str(p["id"]): p for p in profiles if "id" in p}

    def ensure_plant_profiles_seeded(self) -> None:
        """Ensure generated plant profiles from JK-TK/PlantDiseaseDetection exist in DB."""
        from app.services.plant_catalog import generate_all_plant_profiles

        with self._lock:
            existing: dict[str, dict[str, Any]] = {}
            if self._history:
                try:
                    existing = {
                        str(p["id"]): p
                        for p in self._history.list_plant_profiles()
                        if isinstance(p, dict) and p.get("id")
                    }
                except Exception:
                    existing = {}
            elif self._firebase_ready:
                try:
                    raw = fb_rtdb.reference("greencare/plant_profiles").get() or {}
                    if isinstance(raw, dict):
                        existing = {
                            str(k): v for k, v in raw.items() if isinstance(v, dict)
                        }
                except Exception:
                    existing = {}
            else:
                raw_local = self._state.get("firestore", {}).get("plant_profiles", {})
                if isinstance(raw_local, dict):
                    existing = {str(k): v for k, v in raw_local.items() if isinstance(v, dict)}

            generated = generate_all_plant_profiles(use_llm=False, settings=self.settings)
            missing = [p for p in generated if p["id"] not in existing]
            if not missing:
                return

            if self._history:
                self._history.upsert_plant_profiles_bulk(missing)
            if self._firebase_ready:
                try:
                    fb_rtdb.reference("greencare/plant_profiles").update(
                        {p["id"]: p for p in missing}
                    )
                except Exception:
                    pass
            if not self._firebase_ready or self._history is None:
                fs = self._state.setdefault("firestore", {})
                store_map = fs.setdefault("plant_profiles", {})
                for p in missing:
                    store_map[p["id"]] = copy.deepcopy(p)
                if not self._firebase_ready:
                    self._persist_local()

    def list_plant_profiles(self) -> list[dict[str, Any]]:
        self.ensure_plant_profiles_seeded()
        if self._history:
            return self._history.list_plant_profiles()
        if self._firebase_ready:
            raw = fb_rtdb.reference("greencare/plant_profiles").get() or {}
            if isinstance(raw, dict):
                items = [copy.deepcopy(v) for v in raw.values() if isinstance(v, dict)]
                return sorted(items, key=lambda p: str(p.get("name", "")))
        with self._lock:
            raw_local = self._state.get("firestore", {}).get("plant_profiles", {})
            items = [copy.deepcopy(v) for v in raw_local.values() if isinstance(v, dict)]
            return sorted(items, key=lambda p: str(p.get("name", "")))

    def get_plant_profile(self, species: str) -> dict[str, Any]:
        """Fetch generated plant profile from DB, generating & saving it if custom/missing."""
        from app.services.plant_catalog import generate_plant_profile, normalize_plant_id

        self.ensure_plant_profiles_seeded()
        plant_id = normalize_plant_id(species)

        if self._history:
            found = self._history.get_plant_profile(plant_id)
            if found:
                return found
        elif self._firebase_ready:
            try:
                found = fb_rtdb.reference(f"greencare/plant_profiles/{plant_id}").get()
                if isinstance(found, dict):
                    return found
            except Exception:
                pass
        else:
            with self._lock:
                found = self._state.get("firestore", {}).get("plant_profiles", {}).get(plant_id)
                if isinstance(found, dict):
                    return copy.deepcopy(found)

        generated = generate_plant_profile(species, use_llm=False, settings=self.settings)
        self._save_plant_profile(generated)
        return generated

    def _save_plant_profile(self, profile: dict[str, Any]) -> None:
        pid = str(profile["id"])
        if self._history:
            self._history.upsert_plant_profile(
                pid,
                str(profile.get("name", pid)),
                int(profile.get("updated_at") or time.time()),
                profile,
            )
        if self._firebase_ready:
            try:
                fb_rtdb.reference(f"greencare/plant_profiles/{pid}").set(profile)
            except Exception:
                pass
        if not self._firebase_ready or self._history is None:
            with self._lock:
                fs = self._state.setdefault("firestore", {})
                fs.setdefault("plant_profiles", {})[pid] = copy.deepcopy(profile)
                if not self._firebase_ready:
                    self._persist_local()

    def regenerate_plant_profiles(
        self,
        *,
        use_llm: bool = False,
        plant_type: str | None = None,
    ) -> list[dict[str, Any]]:
        """Generate (optionally via LLM) and persist plant profiles into DB."""
        from app.services.plant_catalog import generate_all_plant_profiles, generate_plant_profile

        if plant_type and plant_type.strip():
            profile = generate_plant_profile(plant_type.strip(), use_llm=use_llm, settings=self.settings)
            self._save_plant_profile(profile)
            return [profile]

        profiles = generate_all_plant_profiles(use_llm=use_llm, settings=self.settings)
        if self._history:
            self._history.upsert_plant_profiles_bulk(profiles)
        if self._firebase_ready:
            try:
                fb_rtdb.reference("greencare/plant_profiles").set({p["id"]: p for p in profiles})
            except Exception:
                pass
        if not self._firebase_ready or self._history is None:
            with self._lock:
                fs = self._state.setdefault("firestore", {})
                fs["plant_profiles"] = {p["id"]: copy.deepcopy(p) for p in profiles}
                if not self._firebase_ready:
                    self._persist_local()
        return profiles

    def list_zones(self) -> list[dict[str, Any]]:
        from app.services.plant_catalog import normalize_plant_id

        profiles = self._profiles_map()
        if self._firebase_ready:
            raw_zones = fb_rtdb.reference("greencare/zones").get() or {}
            docs = []
            for zid, zdoc in raw_zones.items():
                if not isinstance(zdoc, dict):
                    continue
                pid = normalize_plant_id(str(zdoc.get("species") or ""))
                prof = profiles.get(pid) or self.get_plant_profile(str(zdoc.get("species") or "Tomato"))
                docs.append(self._normalize_zone_meta(zid, zdoc, plant_profile=prof))
            return sorted(docs, key=lambda d: d.get("id", ""))
        with self._lock:
            zones = list(self._state["firestore"]["zones"].values())
            docs = []
            for z in zones:
                pid = normalize_plant_id(str(z.get("species") or ""))
                prof = profiles.get(pid) or self.get_plant_profile(str(z.get("species") or "Tomato"))
                docs.append(self._normalize_zone_meta(str(z.get("id", "")), z, plant_profile=prof))
            return sorted(docs, key=lambda d: d.get("id", ""))

    def get_zone(self, zone_id: str) -> dict[str, Any] | None:
        if self._firebase_ready:
            raw = fb_rtdb.reference(f"greencare/zones/{zone_id}").get()
            if not isinstance(raw, dict):
                return None
            prof = self.get_plant_profile(str(raw.get("species") or "Tomato"))
            return self._normalize_zone_meta(zone_id, raw, plant_profile=prof)
        with self._lock:
            z = self._state["firestore"]["zones"].get(zone_id)
            if not z:
                return None
            prof = self.get_plant_profile(str(z.get("species") or "Tomato"))
            return self._normalize_zone_meta(zone_id, z, plant_profile=prof)

    def upsert_zone(
        self,
        zone_id: str,
        name: str,
        description: str = "",
        *,
        species: str | None = None,
        plant_count: int | None = None,
        growth_stage: str | None = None,
        is_active: bool | None = None,
    ) -> dict[str, Any]:
        """Create or update a zone in RTDB/local store and ensure its DB plant profile exists."""
        from app.services.plant_catalog import resolve_plant_name

        now = int(time.time())
        default_actuators = {
            "pump": {"state": False, "auto_cutoff_sec": 30, "started_at": None},
            "roof_hatch": {"state": False},
            "ventilation": {"state": False},
            "led_lights": {"state": False, "mode": "AUTO_16H"},
        }
        default_live = format_esp_telemetry_payload(
            zone_id,
            name,
            temperature=24.0,
            air_humidity=62.0,
            soil_moisture=52.0,
            luminosity=5000.0,
            co_level=18.0,
            rain=False,
            zone_acts=default_actuators,
            now_sec=now,
        )

        clean_species = resolve_plant_name(species) if species and species.strip() else None
        clean_stage = growth_stage.strip().upper() if growth_stage and growth_stage.strip() else None
        if clean_stage not in (None, "CHILD", "ADULT"):
            clean_stage = None

        if self._firebase_ready:
            zone_ref = fb_rtdb.reference(f"greencare/zones/{zone_id}")
            existing = zone_ref.get() or {}
            existing_dict = existing if isinstance(existing, dict) else {}
            existing_live = existing_dict.get("live")
            if not isinstance(existing_live, dict):
                zone_ref.child("live").set(default_live)
            else:
                zone_ref.child("live").update({"zone_id": zone_id, "zone_name": name})
            if not isinstance(existing_dict.get("actuator_modes"), dict):
                zone_ref.child("actuator_modes").set(dict(_DEFAULT_ACTUATOR_MODES))

            resolved_species = clean_species or str(existing_dict.get("species") or "Tomato")
            resolved_count = (
                int(plant_count)
                if plant_count is not None
                else int(existing_dict.get("plant_count") or 10)
            )
            resolved_stage = clean_stage or str(existing_dict.get("growth_stage") or "CHILD")
            resolved_active = (
                bool(is_active) if is_active is not None else bool(existing_dict.get("is_active", True))
            )

            zone_updates: dict[str, Any] = {
                "id": zone_id,
                "name": name,
                "species": resolved_species,
                "plant_count": max(1, resolved_count),
                "growth_stage": resolved_stage,
                "is_active": resolved_active,
                "updated_at": now * 1000,
            }
            if description:
                zone_updates["description"] = description
                zone_updates["location"] = description
            if "created_at" not in existing_dict:
                zone_updates["created_at"] = now * 1000
            zone_ref.update(zone_updates)

            prof = self.get_plant_profile(resolved_species)
            return self._normalize_zone_meta(
                zone_id,
                {**existing_dict, **zone_updates},
                plant_profile=prof,
            )

        with self._lock:
            existing = self._state["firestore"]["zones"].get(zone_id, {})
            resolved_species = clean_species or str(existing.get("species") or "Tomato")
            resolved_count = (
                int(plant_count)
                if plant_count is not None
                else int(existing.get("plant_count") or 10)
            )
            resolved_stage = clean_stage or str(existing.get("growth_stage") or "CHILD")
            resolved_active = (
                bool(is_active) if is_active is not None else bool(existing.get("is_active", True))
            )
            doc_payload = {
                "id": zone_id,
                "name": name,
                "location": description or existing.get("location") or "Serre Chott Mariem",
                "species": resolved_species,
                "growth_stage": resolved_stage,
                "plant_count": max(1, resolved_count),
                "is_active": resolved_active,
                "created_at": existing.get("created_at") or now,
            }
            self._state["firestore"]["zones"][zone_id] = doc_payload
            self._state["rtdb"]["live_telemetry"].setdefault(zone_id, default_live)
            self._state["rtdb"]["actuators"].setdefault(zone_id, default_actuators)
            self._persist_local()
        prof = self.get_plant_profile(resolved_species)
        return self._normalize_zone_meta(zone_id, doc_payload, plant_profile=prof)

    def update_zone_stage(self, zone_id: str, growth_stage: str) -> dict[str, Any] | None:
        stage = growth_stage.strip().upper()
        if stage not in ("CHILD", "ADULT"):
            raise ValueError("growth_stage must be CHILD or ADULT")
        existing = self.get_zone(zone_id)
        if not existing:
            return None
        return self.upsert_zone(
            zone_id=zone_id,
            name=str(existing.get("name") or zone_id),
            description=str(existing.get("location") or ""),
            species=str(existing.get("species") or "Tomato"),
            plant_count=int(existing.get("plant_count") or 10),
            growth_stage=stage,
            is_active=bool(existing.get("is_active", True)),
        )

    def delete_zone(self, zone_id: str) -> None:
        """Remove a greenhouse zone from RTDB (/greencare/zones/{zone_id})."""
        if self._firebase_ready:
            fb_rtdb.reference(f"greencare/zones/{zone_id}").delete()
            return

        with self._lock:
            self._state["firestore"]["zones"].pop(zone_id, None)
            self._state["rtdb"]["live_telemetry"].pop(zone_id, None)
            self._state["rtdb"]["actuators"].pop(zone_id, None)
            self._persist_local()

    def list_plants(self, zone_id: str | None = None) -> list[dict[str, Any]]:
        with self._lock:
            plants = list(self._state.get("firestore", {}).get("plants", {}).values())
            if not plants:
                plants = list(_build_seed_state(self.settings)["firestore"]["plants"].values())
            if zone_id:
                plants = [p for p in plants if p.get("zone_id") == zone_id]
            return copy.deepcopy(plants)

    def list_users(self) -> list[dict[str, Any]]:
        if self._firebase_ready:
            docs = [doc.to_dict() for doc in self._fs_client.collection("users").stream()]
            return sorted([_strip_secret_fields(d) for d in docs], key=lambda u: u.get("created_at", 0), reverse=True)
        with self._lock:
            users = [_strip_secret_fields(u) for u in self._state["firestore"]["users"].values()]
            return sorted(users, key=lambda u: u.get("created_at", 0), reverse=True)

    def get_user(self, uid: str) -> dict[str, Any] | None:
        if self._firebase_ready:
            snap = self._fs_client.collection("users").document(uid).get()
            return _strip_secret_fields(snap.to_dict()) if snap.exists else None
        with self._lock:
            u = self._state["firestore"]["users"].get(uid)
            return _strip_secret_fields(u) if u else None

    def get_user_by_email(self, email: str) -> dict[str, Any] | None:
        norm = email.strip().lower()
        if not norm:
            return None
        if self._firebase_ready:
            docs = list(
                self._fs_client.collection("users")
                .where(filter=FieldFilter("email", "==", norm))
                .limit(1)
                .stream()
            )
            return _strip_secret_fields(docs[0].to_dict()) if docs else None
        with self._lock:
            for u in self._state["firestore"]["users"].values():
                if str(u.get("email") or "").strip().lower() == norm:
                    return _strip_secret_fields(u)
            return None

    def authenticate_local_user(self, email: str, password: str) -> dict[str, Any] | None:
        """Verify email and password in local simulator mode."""
        with self._lock:
            norm = email.strip().lower()
            for user in self._state["firestore"]["users"].values():
                if user.get("email", "").lower() == norm:
                    if verify_password(password, user.get("password_hash", "")):
                        return _strip_secret_fields(user)
                    return None
        return None

    def create_user(self, email: str, password: str, name: str, role: str = "user") -> dict[str, Any]:
        now = int(time.time())
        if self._firebase_ready:
            fb_user = fb_auth.create_user(email=email, password=password, display_name=name)
            fb_auth.set_custom_user_claims(fb_user.uid, {"role": role})
            doc = {
                "uid": fb_user.uid,
                "email": email,
                "name": name,
                "role": role,
                "status": "active",
                "created_at": now,
            }
            self._fs_client.collection("users").document(fb_user.uid).set(doc)
            return doc

        with self._lock:
            norm = email.strip().lower()
            for existing in self._state["firestore"]["users"].values():
                if existing.get("email", "").lower() == norm:
                    raise ValueError(f"Email {email} already exists")
            uid = f"uid_{uuid.uuid4().hex[:10]}"
            doc = {
                "uid": uid,
                "email": norm,
                "name": name.strip(),
                "role": role,
                "status": "active",
                "created_at": now,
                "password_hash": _hash_password(password),
            }
            self._state["firestore"]["users"][uid] = doc
            self._persist_local()
            return _strip_secret_fields(doc)

    def update_user(
        self,
        uid: str,
        role: str | None = None,
        status: str | None = None,
        name: str | None = None,
    ) -> dict[str, Any] | None:
        if self._firebase_ready:
            doc_ref = self._fs_client.collection("users").document(uid)
            snap = doc_ref.get()
            if not snap.exists:
                return None
            updates: dict[str, Any] = {}
            if role is not None:
                updates["role"] = role
                fb_auth.set_custom_user_claims(uid, {"role": role})
            if status is not None:
                updates["status"] = status
                fb_auth.update_user(uid, disabled=(status == "suspended"))
            if name is not None:
                updates["name"] = name.strip()
                fb_auth.update_user(uid, display_name=name.strip())
            if updates:
                doc_ref.update(updates)
            return _strip_secret_fields(doc_ref.get().to_dict())

        with self._lock:
            user = self._state["firestore"]["users"].get(uid)
            if not user:
                return None
            if role is not None:
                user["role"] = role
            if status is not None:
                user["status"] = status
            if name is not None:
                user["name"] = name.strip()
            self._persist_local()
            return _strip_secret_fields(user)

    def delete_user(self, uid: str) -> bool:
        if self._firebase_ready:
            doc_ref = self._fs_client.collection("users").document(uid)
            if not doc_ref.get().exists:
                return False
            try:
                fb_auth.delete_user(uid)
            except Exception:
                pass
            doc_ref.delete()
            return True

        with self._lock:
            if uid not in self._state["firestore"]["users"]:
                return False
            del self._state["firestore"]["users"][uid]
            self._persist_local()
            return True

    def save_telemetry_history(self, records: list[dict[str, Any]]) -> None:
        if self._history:
            self._history.insert(records)
            return
        with self._lock:
            archive = self._state["firestore"]
            history = archive.get("telemetry_history", [])
            known_ids = {row.get("id") for row in history}
            new_records = [record for record in records if record["id"] not in known_ids]
            if new_records:
                archive["telemetry_history"] = (history + new_records)[-4000:]
                try:
                    self._persist_local()
                except OSError:
                    archive["telemetry_history"] = history
                    raise

    def query_telemetry_history(
        self,
        zone_id: str | None = None,
        start_ts: int | None = None,
        end_ts: int | None = None,
        limit: int = 500,
    ) -> list[dict[str, Any]]:
        if self._history:
            return self._history.query(zone_id, start_ts, end_ts, limit)

        with self._lock:
            rows = self._state["firestore"].get("telemetry_history", [])
            filtered = [
                r
                for r in rows
                if (not zone_id or r.get("zone_id") == zone_id)
                and (start_ts is None or r.get("timestamp", 0) >= start_ts)
                and (end_ts is None or r.get("timestamp", 0) <= end_ts)
            ]
            filtered.sort(key=lambda r: r.get("timestamp", 0))
            if len(filtered) > limit:
                filtered = filtered[-limit:]
            return copy.deepcopy(filtered)

    def list_anomaly_logs(self, zone_id: str | None = None, limit: int = 100) -> list[dict[str, Any]]:
        if self._firebase_ready and self._history:
            return self._history.list_anomaly_logs(zone_id=zone_id, limit=limit)

        with self._lock:
            logs = self._state.get("firestore", {}).get("anomaly_logs", [])
            if zone_id:
                logs = [l for l in logs if l.get("zone_id") == zone_id]
            sorted_logs = sorted(logs, key=lambda l: l.get("timestamp", 0), reverse=True)
            return copy.deepcopy(sorted_logs[:limit])

    def append_anomaly_log(self, doc: dict[str, Any]) -> dict[str, Any]:
        payload = copy.deepcopy(doc)
        if "id" not in payload:
            payload["id"] = f"log_{uuid.uuid4().hex[:8]}"
        if self._firebase_ready and self._history:
            self._history.append_anomaly_log(payload)
            return payload
        with self._lock:
            self._state.setdefault("firestore", {}).setdefault("anomaly_logs", []).insert(0, payload)
            self._persist_local()
            return payload

    def append_chat_turn(
        self,
        conv_id: str,
        user_id: str,
        user_msg: str,
        assistant_msg: str,
        action_suggested: dict[str, Any] | None = None,
        suggestions: list[str] | None = None,
        context_summary: dict[str, Any] | None = None,
        previously_shown: list[str] | None = None,
    ) -> dict[str, Any]:
        now = int(time.time())
        new_msgs = [
            {"sender": "USER", "text": user_msg, "action_suggested": None, "timestamp": now},
            {
                "sender": "ASSISTANT",
                "text": assistant_msg,
                "action_suggested": action_suggested,
                "timestamp": now,
            },
        ]
        def updated_turn(conversation: dict[str, Any]) -> dict[str, Any]:
            if conversation["user_id"] != user_id:
                raise ValueError("Chat conversation belongs to a different user")
            return conversation | {
                "timestamp": now,
                "messages": conversation.get("messages", []) + new_msgs,
            } | _chat_metadata(conversation, suggestions, context_summary, previously_shown)

        new_conversation = {"id": conv_id, "user_id": user_id, "messages": []}
        if self._history:
            existing = self._history.get_conversation_raw(conv_id)
            updated = updated_turn(existing if existing is not None else new_conversation)
            self._history.upsert_conversation(conv_id, user_id, now, updated)
            return updated

        with self._lock:
            convs = self._state.setdefault("firestore", {}).setdefault("chat_conversations", {})
            convs[conv_id] = updated_turn(convs.get(conv_id, new_conversation))
            self._persist_local()
            return copy.deepcopy(convs[conv_id])

    def set_conversation_suggestions(
        self,
        conv_id: str,
        user_id: str,
        suggestions: list[str],
        context_summary: dict[str, Any] | None = None,
        previously_shown: list[str] | None = None,
    ) -> None:
        if self._history:
            doc = self._history.get_conversation(conv_id, user_id)
            if doc:
                doc.update(_chat_metadata(doc, suggestions, context_summary, previously_shown))
                self._history.upsert_conversation(conv_id, user_id, int(doc.get("timestamp", time.time())), doc)
            return
        with self._lock:
            conv = self._state.get("firestore", {}).get("chat_conversations", {}).get(conv_id)
            if not conv or conv.get("user_id") != user_id:
                return
            conv.update(_chat_metadata(conv, suggestions, context_summary, previously_shown))
            self._persist_local()

    def get_conversation(self, conv_id: str, user_id: str) -> dict[str, Any] | None:
        if self._history:
            return self._history.get_conversation(conv_id, user_id)
        with self._lock:
            conv = self._state.get("firestore", {}).get("chat_conversations", {}).get(conv_id)
            if not conv or conv.get("user_id") != user_id:
                return None
            return copy.deepcopy(conv)

    def list_conversations(self, user_id: str) -> list[dict[str, Any]]:
        if self._history:
            return self._history.list_conversations(user_id)
        with self._lock:
            convs = [c for c in self._state.get("firestore", {}).get("chat_conversations", {}).values() if c.get("user_id") == user_id]
            return sorted(copy.deepcopy(convs), key=lambda c: c.get("timestamp", 0), reverse=True)

    def delete_conversation(self, conv_id: str, user_id: str) -> bool:
        if self._history:
            return self._history.delete_conversation(conv_id, user_id)
        with self._lock:
            convs = self._state.get("firestore", {}).get("chat_conversations", {})
            conv = convs.get(conv_id)
            if not conv or conv.get("user_id") != user_id:
                return False
            del convs[conv_id]
            self._persist_local()
            return True


_datastore_instance: DataStore | None = None
_datastore_lock = threading.Lock()


def get_datastore() -> DataStore:
    """Return singleton DataStore instance."""
    global _datastore_instance
    if _datastore_instance is None:
        with _datastore_lock:
            if _datastore_instance is None:
                _datastore_instance = DataStore()
    return _datastore_instance


def set_datastore_for_tests(store: DataStore | None) -> None:
    """Override singleton DataStore (intended for pytest isolation)."""
    global _datastore_instance
    with _datastore_lock:
        _datastore_instance = store

"""Telemetry, Actuator Control, Historical Supervision, CSV Export & Anomaly endpoints."""

from __future__ import annotations

import asyncio
import csv
import io
import json
import time
import uuid
from datetime import datetime
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from app.core.firebase import DataStore, get_datastore
from app.core.security import AuthenticatedUser, get_current_user, require_admin
from app.tasks.archiver import archive_telemetry_snapshot
from app.tasks.telemetry_simulator import evaluate_esp32_automation

router = APIRouter(prefix="/telemetry", tags=["telemetry"])

ALLOWED_ACTUATORS = {"pump", "roof_hatch", "ventilation", "led_lights"}


class ActuatorUpdateRequest(BaseModel):
    state: bool | None = None
    auto_cutoff_sec: int | None = Field(default=None, ge=5, le=90)
    mode: Literal["AUTO_16H", "AUTO_14H", "MANUAL"] | None = None
    is_auto: bool | None = None


class SimulateEventRequest(BaseModel):
    event: Literal[
        "auto_watering",
        "heat_wave",
        "rain",
        "tank_low",
        "leak",
        "co_emergency",
        "reset",
    ]
    zone_id: str | None = None


class AnomalyCreateRequest(BaseModel):
    zone_id: str = "zone_1"
    plant_id: str = "plant_04"
    anomaly_type: str
    confidence: float = Field(ge=0.0, le=1.0)


class AnomalyAckRequest(BaseModel):
    user_action_taken: str = "ACKNOWLEDGED_AND_INSPECTED"


class ZoneStageUpdateRequest(BaseModel):
    growth_stage: Literal["CHILD", "ADULT"]


def _parse_ts(value: str | None) -> int | None:
    if not value:
        return None
    val = value.strip()
    if val.isdigit():
        return int(val)
    try:
        iso = val.replace("Z", "+00:00")
        return int(datetime.fromisoformat(iso).timestamp())
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=f"Invalid timestamp/date format: '{value}'") from exc


@router.get("/plants")
def list_plant_profiles_endpoint(
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Return DB-persisted child/adult agronomic profiles derived from JK-TK/PlantDiseaseDetection."""
    items = store.list_plant_profiles()
    return {
        "source_model": "JK-TK/PlantDiseaseDetection",
        "count": len(items),
        "items": items,
    }


@router.patch("/zones/{zone_id}/stage")
def update_zone_stage_endpoint(
    zone_id: str,
    body: ZoneStageUpdateRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Persist growth stage (CHILD / ADULT) for a zone."""
    updated = store.update_zone_stage(zone_id, body.growth_stage)
    if not updated:
        raise HTTPException(status_code=404, detail=f"Zone '{zone_id}' not found")
    return {"zone": updated}


@router.get("/live")
def get_live_telemetry_snapshot(
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Return live RTDB telemetry, actuators, active anomalies, zone metadata, and DB plant profiles."""
    return {
        "mode": store.mode,
        "zones": store.list_zones(),
        "plant_profiles": store.list_plant_profiles(),
        "live_telemetry": store.get_live_telemetry(),
        "actuators": store.get_actuators(),
        "active_anomalies": store.get_active_anomalies(),
    }


@router.get("/stream")
async def stream_live_telemetry(
    request: Request,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> StreamingResponse:
    """Server-Sent Events stream pushing live telemetry updates every 2 seconds."""

    async def event_generator():
        while True:
            if await request.is_disconnected():
                break
            payload = {
                "mode": store.mode,
                "zones": store.list_zones(),
                "live_telemetry": store.get_live_telemetry(),
                "actuators": store.get_actuators(),
                "active_anomalies": store.get_active_anomalies(),
            }
            yield f"data: {json.dumps(payload)}\n\n"
            await asyncio.sleep(2.0)

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )


@router.post("/actuators/{zone_id}/{actuator}")
def update_zone_actuator(
    zone_id: str,
    actuator: str,
    body: ActuatorUpdateRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Toggle or configure a zone actuator in RTDB with safety checks."""
    if actuator not in ALLOWED_ACTUATORS:
        raise HTTPException(status_code=400, detail=f"Unknown actuator '{actuator}'")

    live = store.get_live_telemetry(zone_id)
    if not live:
        raise HTTPException(status_code=404, detail=f"Zone '{zone_id}' not found")

    payload: dict[str, Any] = {}
    if body.state is not None:
        payload["state"] = body.state
    if body.is_auto is not None:
        payload["is_auto"] = body.is_auto
    elif actuator == "led_lights" and body.mode is not None:
        payload["is_auto"] = body.mode.startswith("AUTO")
    elif body.state is not None:
        payload["is_auto"] = False

    if actuator == "pump":
        if body.state and float(live.get("water_tank_level", 0.0)) < 10.0:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Cannot activate pump: water tank level is critically low (< 10%)",
            )
        if body.auto_cutoff_sec is not None:
            payload["auto_cutoff_sec"] = body.auto_cutoff_sec
        if body.state is not None:
            payload["started_at"] = int(time.time()) if body.state else None
            payload["is_emergency"] = False

    if actuator == "led_lights":
        if body.mode is not None:
            payload["mode"] = body.mode
        elif body.is_auto is True:
            payload["mode"] = "AUTO_16H"
        elif payload.get("is_auto") is False:
            payload["mode"] = "MANUAL"

    if not payload:
        raise HTTPException(status_code=400, detail="No actuator updates provided")

    updated = store.update_actuator(zone_id, actuator, payload)
    if payload.get("is_auto") is True:
        evaluate_esp32_automation(store=store)
        updated = store.get_actuators(zone_id).get(actuator, updated)
    return {"zone_id": zone_id, "actuator": actuator, "data": updated}


@router.post("/simulate-event")
def simulate_greenhouse_event(
    body: SimulateEventRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Trigger a greenhouse simulation event and evaluate backend ESP32 automation."""
    now = int(time.time())
    live_all = store.get_live_telemetry()
    zone_ids = sorted(live_all.keys())
    if not zone_ids:
        raise HTTPException(status_code=404, detail="No greenhouse zones available")

    target_zone = body.zone_id if (body.zone_id and body.zone_id in live_all) else None

    if body.event == "auto_watering":
        target = target_zone or min(
            zone_ids, key=lambda z: float(live_all[z].get("soil_moisture", 50.0))
        )
        for zid in zone_ids:
            r = dict(live_all[zid])
            if float(r.get("water_tank_level", 0.0)) < 55.0:
                r["water_tank_level"] = 65.0
            if zid == target:
                r["soil_moisture"] = 24.0
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
        store.update_actuator(target, "pump", {"is_auto": True, "is_emergency": False})
        evaluate_esp32_automation(store=store, now_ts=now)

    elif body.event == "heat_wave":
        for zid in zone_ids:
            r = dict(live_all[zid])
            r["temperature"] = 33.8
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
            store.update_actuator(zid, "ventilation", {"is_auto": True})
        evaluate_esp32_automation(store=store, now_ts=now)

    elif body.event == "rain":
        for zid in zone_ids:
            r = dict(live_all[zid])
            r["rain"] = True
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
            store.update_actuator(zid, "roof_hatch", {"is_auto": True})
        evaluate_esp32_automation(store=store, now_ts=now)

    elif body.event == "tank_low":
        for zid in zone_ids:
            r = dict(live_all[zid])
            r["water_tank_level"] = 8.0
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
        evaluate_esp32_automation(store=store, now_ts=now)

    elif body.event == "leak":
        target = target_zone or (zone_ids[1] if len(zone_ids) > 1 else zone_ids[0])
        for zid in zone_ids:
            store.update_actuator(
                zid, "pump", {"state": False, "started_at": None, "is_emergency": False}
            )
        store.upsert_active_anomaly(
            "alert_water_leak",
            {
                "zone_id": target,
                "plant_id": "esp32_controller",
                "anomaly_type": f"WATER_LEAK:{target}",
                "confidence": 1.0,
                "timestamp": now,
                "acknowledged": False,
            },
        )
        store.append_anomaly_log(
            {
                "zone_id": target,
                "plant_id": "esp32_controller",
                "anomaly_type": f"WATER_LEAK:{target}",
                "confidence": 1.0,
                "timestamp": now,
                "user_action_taken": "PENDING_REVIEW",
            }
        )

    elif body.event == "co_emergency":
        for zid in zone_ids:
            r = dict(live_all[zid])
            r["co_level"] = 182.0
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
        evaluate_esp32_automation(store=store, now_ts=now)

    elif body.event == "reset":
        default_moistures = [58.0, 36.0, 66.0, 49.0]
        default_temps = [24.6, 25.4, 23.2, 24.1]
        for idx, zid in enumerate(zone_ids):
            r = dict(live_all[zid])
            r["soil_moisture"] = default_moistures[idx % len(default_moistures)]
            r["temperature"] = default_temps[idx % len(default_temps)]
            r["air_humidity"] = 62.0
            r["luminosity"] = 4800.0
            r["water_tank_level"] = 82.5
            r["co_level"] = 15.0
            r["rain"] = False
            r["last_updated"] = now
            store.set_live_telemetry(zid, r)
            store.update_actuator(
                zid,
                "pump",
                {"state": False, "auto_cutoff_sec": 30, "is_auto": True, "is_emergency": False, "started_at": None},
            )
            store.update_actuator(
                zid, "roof_hatch", {"state": False, "is_auto": True, "rain_watering": False}
            )
            store.update_actuator(zid, "ventilation", {"state": False, "is_auto": True})
            store.update_actuator(zid, "led_lights", {"is_auto": True})

        for sim_alert_id in ("alert_co_emergency", "alert_tank_low", "alert_water_leak", "alert_heat_wave"):
            store.acknowledge_anomaly(sim_alert_id, user_action="SIMULATION_RESET")
        evaluate_esp32_automation(store=store, now_ts=now)

    return {
        "event": body.event,
        "mode": store.mode,
        "zones": store.list_zones(),
        "live_telemetry": store.get_live_telemetry(),
        "actuators": store.get_actuators(),
        "active_anomalies": store.get_active_anomalies(),
    }


@router.get("/history")
def get_telemetry_history(
    zone_id: str | None = Query(default=None),
    start_date: str | None = Query(default=None),
    end_date: str | None = Query(default=None),
    limit: int = Query(default=500, ge=1, le=2000),
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Fetch filtered historical telemetry records."""
    start_ts = _parse_ts(start_date)
    end_ts = _parse_ts(end_date)
    items = store.query_telemetry_history(zone_id=zone_id, start_ts=start_ts, end_ts=end_ts, limit=limit)
    return {"count": len(items), "items": items}


@router.get("/history/export")
def export_telemetry_history_csv(
    zone_id: str | None = Query(default=None),
    start_date: str | None = Query(default=None),
    end_date: str | None = Query(default=None),
    limit: int = Query(default=2000, ge=1, le=5000),
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> StreamingResponse:
    """Export filtered historical telemetry records as a downloadable CSV file."""
    start_ts = _parse_ts(start_date)
    end_ts = _parse_ts(end_date)
    items = store.query_telemetry_history(zone_id=zone_id, start_ts=start_ts, end_ts=end_ts, limit=limit)

    buf = io.StringIO()
    fieldnames = [
        "zone_id",
        "timestamp",
        "iso_time",
        "soil_moisture",
        "temperature",
        "air_humidity",
        "luminosity",
        "water_tank_level",
        "co_level",
        "rain",
    ]
    writer = csv.DictWriter(buf, fieldnames=fieldnames)
    writer.writeheader()
    for row in items:
        ts = int(row.get("timestamp", 0))
        writer.writerow(
            {
                "zone_id": row.get("zone_id", ""),
                "timestamp": ts,
                "iso_time": datetime.fromtimestamp(ts).isoformat(),
                "soil_moisture": row.get("soil_moisture", ""),
                "temperature": row.get("temperature", ""),
                "air_humidity": row.get("air_humidity", ""),
                "luminosity": row.get("luminosity", ""),
                "water_tank_level": row.get("water_tank_level", ""),
                "co_level": row.get("co_level", ""),
                "rain": row.get("rain", False),
            }
        )

    buf.seek(0)
    filename = f"greencare_telemetry_{zone_id or 'all'}_{int(time.time())}.csv"
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@router.post("/archive-now")
def trigger_manual_archive(
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Manually archive the current telemetry snapshot."""
    archived = archive_telemetry_snapshot(store=store)
    return {"archived_count": len(archived), "items": archived}


@router.get("/anomalies")
def list_anomalies(
    zone_id: str | None = Query(default=None),
    limit: int = Query(default=500, ge=1, le=2000),
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Return active RTDB anomalies and historical Firestore anomaly_logs."""
    active_raw = store.get_active_anomalies()
    active_list = [
        {"id": aid, **payload}
        for aid, payload in active_raw.items()
        if not zone_id or payload.get("zone_id") == zone_id
    ]
    active_list.sort(key=lambda a: a.get("timestamp", 0), reverse=True)
    logs = store.list_anomaly_logs(zone_id=zone_id, limit=limit)
    return {"active_anomalies": active_list, "logs": logs}


@router.post("/anomalies", status_code=status.HTTP_201_CREATED)
def ingest_edge_anomaly(
    body: AnomalyCreateRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Ingest a new edge CV anomaly detection into RTDB alerts and Firestore logs."""
    now = int(time.time())
    alert_id = f"alert_{uuid.uuid4().hex[:8]}"
    alert_doc = {
        "zone_id": body.zone_id,
        "plant_id": body.plant_id,
        "anomaly_type": body.anomaly_type,
        "confidence": round(body.confidence, 4),
        "timestamp": now,
        "acknowledged": False,
    }
    store.upsert_active_anomaly(alert_id, alert_doc)
    log_doc = store.append_anomaly_log(
        {
            "zone_id": body.zone_id,
            "plant_id": body.plant_id,
            "anomaly_type": body.anomaly_type,
            "confidence": round(body.confidence, 4),
            "timestamp": now,
            "user_action_taken": "PENDING_REVIEW",
        }
    )
    return {"alert_id": alert_id, "alert": alert_doc, "log": log_doc}


@router.patch("/anomalies/{alert_id}/acknowledge")
def acknowledge_edge_anomaly(
    alert_id: str,
    body: AnomalyAckRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Acknowledge an active RTDB anomaly alert and record action taken."""
    updated = store.acknowledge_anomaly(alert_id, user_action=body.user_action_taken)
    if not updated:
        raise HTTPException(status_code=404, detail=f"Anomaly '{alert_id}' not found")
    return {"alert_id": alert_id, "alert": updated}

"""Comprehensive API & background-task test suite for the GreenCare backend."""

from __future__ import annotations

import csv
import io
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.core.firebase import DataStore, set_datastore_for_tests
from app.main import create_app
from app.tasks.archiver import archive_telemetry_snapshot
from app.tasks.telemetry_simulator import simulate_telemetry_step


@pytest.fixture()
def client(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setenv("DEMO_MODE", "true")
    monkeypatch.setenv("LLM_PROVIDER", "fallback")
    monkeypatch.setenv("HISTORY_DATABASE_URL", "")
    monkeypatch.delenv("PGHOST", raising=False)
    get_settings.cache_clear()
    settings = get_settings()
    store = DataStore(settings=settings, local_store_path=tmp_path / "test_store.json")
    set_datastore_for_tests(store)
    app = create_app()
    with TestClient(app) as tc:
        yield tc, store
    set_datastore_for_tests(None)
    get_settings.cache_clear()


def _login(tc: TestClient, email: str, password: str) -> str:
    resp = tc.post("/api/v1/admin/demo-login", json={"email": email, "password": password})
    assert resp.status_code == 200, resp.text
    return resp.json()["access_token"]


def test_health_and_scheduler(client):
    tc, _ = client
    resp = tc.get("/health")
    assert resp.status_code == 200
    data = resp.json()
    assert data["status"] == "ok"
    assert data["mode"] == "local_simulator"
    assert data["scheduler_running"] is True
    assert data["zone_count"] == 4


def test_rbac_and_user_crud(client):
    tc, _ = client
    settings = get_settings()

    # Unauthenticated request -> 401
    assert tc.get("/api/v1/admin/users").status_code == 401

    # Standard user -> 403 on admin endpoints
    user_token = _login(tc, "exploitant@greencare.tn", "Exploitant2026!")
    assert tc.get("/api/v1/admin/users", headers={"Authorization": f"Bearer {user_token}"}).status_code == 403

    # Suspended user cannot log in -> 403
    suspended_login = tc.post(
        "/api/v1/admin/demo-login",
        json={"email": "technicien@greencare.tn", "password": "Tech2026!"},
    )
    assert suspended_login.status_code == 403

    # Admin login -> 200 & CRUD
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    list_resp = tc.get("/api/v1/admin/users", headers=headers)
    assert list_resp.status_code == 200
    assert list_resp.json()["count"] >= 3

    create_resp = tc.post(
        "/api/v1/admin/users",
        headers=headers,
        json={
            "email": "nouveau@greencare.tn",
            "password": "Password123!",
            "name": "Nadia Khelil",
            "role": "user",
        },
    )
    assert create_resp.status_code == 201
    created_uid = create_resp.json()["user"]["uid"]

    patch_resp = tc.patch(
        f"/api/v1/admin/users/{created_uid}",
        headers=headers,
        json={"role": "admin", "status": "suspended"},
    )
    assert patch_resp.status_code == 200
    assert patch_resp.json()["user"]["role"] == "admin"
    assert patch_resp.json()["user"]["status"] == "suspended"

    del_resp = tc.delete(f"/api/v1/admin/users/{created_uid}", headers=headers)
    assert del_resp.status_code == 200
    assert del_resp.json()["deleted"] is True


def test_simulator_evaporation_pump_hydration_and_auto_cutoff(client):
    _, store = client
    base_ts = 1_800_000_000

    # Ensure pump is off -> moisture should decrease via evaporation
    store.update_actuator("zone_1", "pump", {"state": False, "started_at": None})
    before_off = store.get_live_telemetry("zone_1")["soil_moisture"]
    simulate_telemetry_step(store=store, now_ts=base_ts)
    after_off = store.get_live_telemetry("zone_1")["soil_moisture"]
    assert after_off < before_off

    # Turn pump on with 30s auto-cutoff -> moisture rises on step
    store.update_actuator("zone_1", "pump", {"state": True, "auto_cutoff_sec": 30, "started_at": base_ts})
    before_on = store.get_live_telemetry("zone_1")["soil_moisture"]
    simulate_telemetry_step(store=store, now_ts=base_ts + 6)
    after_on = store.get_live_telemetry("zone_1")["soil_moisture"]
    assert after_on > before_on
    assert store.get_actuators("zone_1")["pump"]["state"] is True

    # After auto_cutoff_sec elapses -> pump automatically shuts off
    simulate_telemetry_step(store=store, now_ts=base_ts + 35)
    assert store.get_actuators("zone_1")["pump"]["state"] is False


def test_archiver_history_and_csv_export(client):
    tc, store = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    before_count = tc.get("/api/v1/telemetry/history?zone_id=zone_1&limit=1000", headers=headers).json()["count"]
    archived = archive_telemetry_snapshot(store=store, now_ts=1_800_000_900)
    assert len(archived) == 4

    after_resp = tc.get("/api/v1/telemetry/history?zone_id=zone_1&limit=1000", headers=headers)
    assert after_resp.status_code == 200
    assert after_resp.json()["count"] == before_count + 1
    store.save_telemetry_history(archived)
    assert store.query_telemetry_history(zone_id="zone_1", limit=1000) == after_resp.json()["items"]

    csv_resp = tc.get("/api/v1/telemetry/history/export?zone_id=zone_1&limit=50", headers=headers)
    assert csv_resp.status_code == 200
    assert "text/csv" in csv_resp.headers["content-type"]
    rows = list(csv.DictReader(io.StringIO(csv_resp.text)))
    assert len(rows) > 0
    assert {"zone_id", "soil_moisture", "temperature", "air_humidity"}.issubset(rows[0].keys())


def test_ml_water_prediction_and_metrics(client):
    tc, _ = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    metrics_resp = tc.get("/api/v1/ml/metrics", headers=headers)
    assert metrics_resp.status_code == 200
    metrics = metrics_resp.json()
    assert metrics["r2_score"] > 0.85
    assert metrics["n_samples"] == 1200

    pred_resp = tc.post(
        "/api/v1/ml/predict-water-need",
        headers=headers,
        json={"zone_id": "zone_2", "execute_now": False},
    )
    assert pred_resp.status_code == 200
    pred = pred_resp.json()
    assert pred["zone_id"] == "zone_2"
    assert len(pred["daily_schedule"]) == 5
    assert pred["total_5day_ml"] >= 0


def test_agronomist_chat_triggers_pump_in_rtdb(client):
    tc, store = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    assert store.get_actuators("zone_2")["pump"]["state"] is False
    chat_resp = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "Arrose la zone 2 pendant 25 secondes", "zone_id": "zone_2"},
    )
    assert chat_resp.status_code == 200
    body = chat_resp.json()
    assert len(body["tool_calls"]) == 1
    assert body["tool_calls"][0]["executed"] is True
    assert body["tool_calls"][0]["duration_seconds"] == 25
    assert store.get_actuators("zone_2")["pump"]["state"] is True
    assert store.get_actuators("zone_2")["pump"]["auto_cutoff_sec"] == 25


def test_anomaly_ingestion_and_acknowledgement(client):
    tc, _ = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    create_resp = tc.post(
        "/api/v1/telemetry/anomalies",
        headers=headers,
        json={
            "zone_id": "zone_3",
            "plant_id": "plant_21",
            "anomaly_type": "Corn_Gray_leaf_spot",
            "confidence": 0.91,
        },
    )
    assert create_resp.status_code == 201
    alert_id = create_resp.json()["alert_id"]

    ack_resp = tc.patch(
        f"/api/v1/telemetry/anomalies/{alert_id}/acknowledge",
        headers=headers,
        json={"user_action_taken": "FUNGICIDE_APPLIED"},
    )
    assert ack_resp.status_code == 200
    assert ack_resp.json()["alert"]["acknowledged"] is True


def test_esp32_automation_rules(client):
    from app.tasks.telemetry_simulator import evaluate_esp32_automation

    _, store = client
    base_ts = 1_800_000_000

    # 1. Moisture < 30% -> auto pump starts; moisture >= 68% -> auto pump stops
    z2 = store.get_live_telemetry("zone_2")
    z2["soil_moisture"] = 25.0
    store.set_live_telemetry("zone_2", z2)
    evaluate_esp32_automation(store=store, now_ts=base_ts)
    assert store.get_actuators("zone_2")["pump"]["state"] is True
    assert store.get_actuators("zone_2")["pump"]["is_auto"] is True

    z2["soil_moisture"] = 69.0
    store.set_live_telemetry("zone_2", z2)
    evaluate_esp32_automation(store=store, now_ts=base_ts + 5)
    assert store.get_actuators("zone_2")["pump"]["state"] is False

    # 2. Heat wave (> 30C) -> ventilation turns on automatically
    z1 = store.get_live_telemetry("zone_1")
    z1["temperature"] = 33.5
    store.set_live_telemetry("zone_1", z1)
    evaluate_esp32_automation(store=store, now_ts=base_ts + 10)
    assert store.get_actuators("zone_1")["ventilation"]["state"] is True

    # 3. Rain hysteresis: < 45% opens roof_hatch, >= 64% across all zones closes roof_hatch
    for zid in ("zone_1", "zone_2", "zone_3", "zone_4"):
        r = store.get_live_telemetry(zid)
        r["rain"] = True
        r["soil_moisture"] = 40.0 if zid == "zone_1" else 65.0
        store.set_live_telemetry(zid, r)
    evaluate_esp32_automation(store=store, now_ts=base_ts + 15)
    assert store.get_actuators("zone_1")["roof_hatch"]["state"] is True
    assert store.get_actuators("zone_1")["roof_hatch"]["rain_watering"] is True

    r1 = store.get_live_telemetry("zone_1")
    r1["soil_moisture"] = 65.0
    store.set_live_telemetry("zone_1", r1)
    evaluate_esp32_automation(store=store, now_ts=base_ts + 20)
    assert store.get_actuators("zone_1")["roof_hatch"]["rain_watering"] is False
    assert store.get_actuators("zone_1")["roof_hatch"]["state"] is False

    # 4. CO emergency (>= 50 ppm) forces emergency pump, roof, and vents
    r1["co_level"] = 180.0
    store.set_live_telemetry("zone_1", r1)
    evaluate_esp32_automation(store=store, now_ts=base_ts + 25)
    assert store.get_actuators("zone_1")["pump"]["state"] is True
    assert store.get_actuators("zone_1")["pump"]["is_emergency"] is True
    assert store.get_actuators("zone_1")["ventilation"]["state"] is True
    assert store.get_actuators("zone_1")["roof_hatch"]["state"] is True


def test_simulate_event_endpoint(client):
    tc, store = client
    user_token = _login(tc, "exploitant@greencare.tn", "Exploitant2026!")
    headers = {"Authorization": f"Bearer {user_token}"}

    # auto_watering drops driest zone moisture & triggers pump automatically
    r_auto = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "auto_watering", "zone_id": "zone_2"},
    )
    assert r_auto.status_code == 200
    data_auto = r_auto.json()
    assert data_auto["live_telemetry"]["zone_2"]["soil_moisture"] == 24.0
    assert data_auto["actuators"]["zone_2"]["pump"]["state"] is True
    assert data_auto["actuators"]["zone_2"]["pump"]["is_auto"] is True

    # tank_low drops water tank & immediately cuts off active pump
    r_tank = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "tank_low"},
    )
    assert r_tank.status_code == 200
    assert r_tank.json()["live_telemetry"]["zone_2"]["water_tank_level"] == 8.0
    assert r_tank.json()["actuators"]["zone_2"]["pump"]["state"] is False

    # heat_wave -> vents ON
    r_heat = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "heat_wave"},
    )
    assert r_heat.status_code == 200
    assert r_heat.json()["actuators"]["zone_1"]["ventilation"]["state"] is True

    # co_emergency -> emergency sprinkling & alert
    r_co = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "co_emergency"},
    )
    assert r_co.status_code == 200
    assert r_co.json()["actuators"]["zone_1"]["pump"]["is_emergency"] is True
    assert "alert_co_emergency" in r_co.json()["active_anomalies"]

    # leak -> leak alert created
    r_leak = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "leak", "zone_id": "zone_2"},
    )
    assert r_leak.status_code == 200
    assert "alert_water_leak" in r_leak.json()["active_anomalies"]

    # rain -> rain enabled
    r_rain = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "rain"},
    )
    assert r_rain.status_code == 200
    assert r_rain.json()["live_telemetry"]["zone_1"]["rain"] is True

    # reset -> restores nominal values and shuts off pumps
    r_reset = tc.post(
        "/api/v1/telemetry/simulate-event",
        headers=headers,
        json={"event": "reset"},
    )
    assert r_reset.status_code == 200
    reset_data = r_reset.json()
    assert reset_data["live_telemetry"]["zone_1"]["rain"] is False
    assert reset_data["live_telemetry"]["zone_1"]["co_level"] == 15.0
    assert reset_data["actuators"]["zone_1"]["pump"]["state"] is False
    assert store.get_actuators("zone_1")["pump"]["is_emergency"] is False


def test_settings_loads_dotenv_and_firebase_token_auth(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    from datetime import datetime, timezone
    from unittest.mock import MagicMock

    from app.core import security
    from app.core.config import Settings, _BACKEND_DIR
    from app.core.firebase import _strip_secret_fields

    # 1. Settings config points to backend/.env (not env.json)
    env_files = Settings.model_config.get("env_file")
    assert isinstance(env_files, tuple)
    assert _BACKEND_DIR / ".env" in env_files

    cred_file = tmp_path / "sa.json"
    cred_file.write_text("{}", encoding="utf-8")
    env_file = tmp_path / ".env"
    env_file.write_text(
        f"DEMO_MODE=false\n"
        f"FIREBASE_CREDENTIALS_PATH={cred_file}\n"
        f"FIREBASE_DATABASE_URL=https://example-default-rtdb.firebaseio.com\n",
        encoding="utf-8",
    )
    monkeypatch.delenv("DEMO_MODE", raising=False)
    fb_settings = Settings(_env_file=env_file)
    assert fb_settings.DEMO_MODE is False
    assert fb_settings.firebase_enabled is True

    # 2. Firebase ID token is verified via fb_auth.verify_id_token when firebase_enabled is True
    mock_verify = MagicMock(
        return_value={
            "uid": "fb_admin_1",
            "email": "admin@greencare.tn",
            "name": "Admin",
            "role": "admin",
        }
    )
    monkeypatch.setattr(security.fb_auth, "verify_id_token", mock_verify)

    fake_store = MagicMock()
    fake_store.get_user.return_value = {
        "uid": "fb_admin_1",
        "email": "admin@greencare.tn",
        "name": "Admin",
        "role": "admin",
        "status": "active",
    }

    authed = security.authenticate_token("eyJ.fake.jwt", store=fake_store, settings=fb_settings)
    assert authed.uid == "fb_admin_1"
    assert authed.role == "admin"
    mock_verify.assert_called_once_with("eyJ.fake.jwt", clock_skew_seconds=10)

    # 3. DatetimeWithNanoseconds / datetime created_at is normalized to int for sorting/UI
    dt = datetime(2026, 11, 28, 12, 0, 0, tzinfo=timezone.utc)
    cleaned = _strip_secret_fields({"uid": "u1", "created_at": dt, "password_hash": "secret"})
    assert "password_hash" not in cleaned
    assert cleaned["created_at"] == int(dt.timestamp())


def test_local_llm_plain_chat_and_history(client, monkeypatch: pytest.MonkeyPatch):
    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    captured_payloads: list[dict] = []

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        req = httpx.Request("POST", url)
        if json.get("max_tokens") == 120:
            return httpx.Response(
                200,
                request=req,
                json={
                    "choices": [
                        {
                            "message": {
                                "role": "assistant",
                                "content": '["Arroser zone B ?", "Vérifier réservoir ?", "Comparer les zones"]',
                            }
                        }
                    ]
                },
            )
        captured_payloads.append(json)
        idx = len(captured_payloads)
        return httpx.Response(
            200,
            request=req,
            json={
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": f"<think>internal</think>Réponse locale #{idx}",
                        }
                    }
                ]
            },
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    r1 = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "Bonjour, comment va la zone 1 ?", "zone_id": "zone_1"},
    )
    assert r1.status_code == 200
    body1 = r1.json()
    assert body1["provider"] == "lm_studio (google/gemma-4-e4b)"
    assert body1["reply"] == "Réponse locale #1"
    conv_id = body1["conversation_id"]

    r2 = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={
            "message": "Et le réservoir ?",
            "zone_id": "zone_1",
            "conversation_id": conv_id,
        },
    )
    assert r2.status_code == 200
    assert r2.json()["reply"] == "Réponse locale #2"
    second_messages = captured_payloads[1]["messages"]
    assert {"role": "user", "content": "Bonjour, comment va la zone 1 ?"} in second_messages
    assert {"role": "assistant", "content": "Réponse locale #1"} in second_messages


def test_local_llm_tool_calling_triggers_pump(client, monkeypatch: pytest.MonkeyPatch):
    import httpx
    from app.services import llm_agent

    tc, store = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    call_count = 0

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        nonlocal call_count
        req = httpx.Request("POST", url)
        if json.get("max_tokens") == 120:
            return httpx.Response(
                200,
                request=req,
                json={"choices": [{"message": {"role": "assistant", "content": '["Stopper la pompe ?"]'}}]},
            )
        call_count += 1
        if call_count == 1:
            return httpx.Response(
                200,
                request=req,
                json={
                    "choices": [
                        {
                            "message": {
                                "role": "assistant",
                                "content": "",
                                "tool_calls": [
                                    {
                                        "id": "call_1",
                                        "type": "function",
                                        "function": {
                                            "name": "trigger_irrigation",
                                            "arguments": '{"zone_id": "zone_2", "duration_seconds": 20}',
                                        },
                                    }
                                ],
                            }
                        }
                    ]
                },
            )
        return httpx.Response(
            200,
            request=req,
            json={
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": "Irrigation démarrée pour 20s sur la zone 2.",
                        }
                    }
                ]
            },
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    resp = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "Lance l'arrosage sur la zone 2", "zone_id": "zone_2"},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert call_count == 2
    assert body["provider"] == "lm_studio (google/gemma-4-e4b)"
    assert body["tool_calls"][0]["executed"] is True
    assert body["action_suggested"]["type"] == "IRRIGATION_TRIGGERED"
    assert store.get_actuators("zone_2")["pump"]["state"] is True
    assert store.get_actuators("zone_2")["pump"]["auto_cutoff_sec"] == 20


def test_local_llm_unreachable_falls_back_gracefully(client, monkeypatch: pytest.MonkeyPatch):
    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        raise httpx.ConnectError("connection refused")

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    resp = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "Quel est l'état de la serre ?", "zone_id": "zone_1"},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["provider"] == "local_agronomist"
    assert body["reply"]


def _parse_sse_events(raw_text: str) -> list[dict]:
    import json

    events: list[dict] = []
    for line in raw_text.splitlines():
        line = line.strip()
        if line.startswith("data:"):
            payload = line[5:].strip()
            if payload and payload != "[DONE]":
                events.append(json.loads(payload))
    return events


def test_local_llm_stream_tokens_and_thinking(client, monkeypatch: pytest.MonkeyPatch):
    import json
    from contextlib import contextmanager

    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    chunks = [
        {"choices": [{"delta": {"content": "<thi"}}]},
        {"choices": [{"delta": {"content": "nk>Checking moisture</thi"}}]},
        {"choices": [{"delta": {"content": "nk>Bonjour "}}]},
        {"choices": [{"delta": {"content": "la serre."}}]},
    ]

    class _FakeStreamResp:
        status_code = 200

        def raise_for_status(self) -> None:
            return None

        def iter_lines(self):
            for c in chunks:
                yield f"data: {json.dumps(c)}"
            yield "data: [DONE]"

    @contextmanager
    def fake_stream(method: str, url: str, json: dict, headers: dict, timeout: float):
        yield _FakeStreamResp()

    monkeypatch.setattr(llm_agent.httpx, "stream", fake_stream)

    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=headers,
        json={"message": "Bonjour", "zone_id": "zone_1"},
    ) as resp:
        assert resp.status_code == 200
        raw = "".join(resp.iter_text())

    events = _parse_sse_events(raw)
    types = [e["type"] for e in events]
    assert "status" in types
    assert "thought" in types
    assert "token" in types
    assert types[-1] == "done"

    thought_text = "".join(e["delta"] for e in events if e["type"] == "thought")
    token_text = "".join(e["delta"] for e in events if e["type"] == "token")
    assert thought_text == "Checking moisture"
    assert token_text == "Bonjour la serre."
    done_evt = events[-1]
    assert done_evt["provider"] == "lm_studio (google/gemma-4-e4b)"
    assert done_evt["reply"] == "Bonjour la serre."


def test_local_llm_stream_tool_calling_triggers_pump(client, monkeypatch: pytest.MonkeyPatch):
    import json
    from contextlib import contextmanager

    import httpx
    from app.services import llm_agent

    tc, store = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    call_idx = 0

    class _FakeStreamResp:
        def __init__(self, lines: list[str]) -> None:
            self.status_code = 200
            self._lines = lines

        def raise_for_status(self) -> None:
            return None

        def iter_lines(self):
            yield from self._lines

    @contextmanager
    def fake_stream(method: str, url: str, json: dict, headers: dict, timeout: float):
        nonlocal call_idx
        call_idx += 1
        if call_idx == 1:
            lines = [
                f"data: {json_mod.dumps({'choices': [{'delta': {'tool_calls': [{'index': 0, 'id': 'call_1', 'function': {'name': 'trigger_irrigation', 'arguments': '{\"zone_id\": \"zone_2\", '}}]}}]})}",
                f"data: {json_mod.dumps({'choices': [{'delta': {'tool_calls': [{'index': 0, 'function': {'arguments': '\"duration_seconds\": 20}'}}]}}]})}",
                "data: [DONE]",
            ]
        else:
            lines = [
                f"data: {json_mod.dumps({'choices': [{'delta': {'content': 'Pompe lancée '}}]})}",
                f"data: {json_mod.dumps({'choices': [{'delta': {'content': '20s.'}}]})}",
                "data: [DONE]",
            ]
        yield _FakeStreamResp(lines)

    json_mod = json
    monkeypatch.setattr(llm_agent.httpx, "stream", fake_stream)

    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=headers,
        json={"message": "Arrose zone 2 20s", "zone_id": "zone_2"},
    ) as resp:
        assert resp.status_code == 200
        raw = "".join(resp.iter_text())

    events = _parse_sse_events(raw)
    assert call_idx == 2
    tool_events = [e for e in events if e["type"] == "tool"]
    assert [e["status"] for e in tool_events] == ["calling", "done"]
    token_text = "".join(e["delta"] for e in events if e["type"] == "token")
    assert token_text == "Pompe lancée 20s."
    done_evt = events[-1]
    assert done_evt["type"] == "done"
    assert done_evt["action_suggested"]["type"] == "IRRIGATION_TRIGGERED"
    assert store.get_actuators("zone_2")["pump"]["state"] is True
    assert store.get_actuators("zone_2")["pump"]["auto_cutoff_sec"] == 20


def test_local_llm_receives_all_zones_context(client, monkeypatch: pytest.MonkeyPatch):
    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    captured_system: list[str] = []

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        captured_system.append(json["messages"][0]["content"])
        req = httpx.Request("POST", url)
        return httpx.Response(
            200,
            request=req,
            json={"choices": [{"message": {"role": "assistant", "content": "Toutes les zones sont vérifiées."}}]},
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    resp = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "Compare toutes les zones"},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["zone_id"] == "all"
    zone_ids = {z["id"] for z in body["live_context"]["zones"]}
    assert {"zone_1", "zone_2", "zone_3", "zone_4"}.issubset(zone_ids)
    for zid in ("zone_1", "zone_2", "zone_3", "zone_4"):
        assert zid in captured_system[0]


def test_datastore_falls_back_to_local_on_firestore_quota_error(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    from unittest.mock import MagicMock

    from app.core import firebase as fb_mod
    from app.core.config import Settings

    cred_file = tmp_path / "sa.json"
    cred_file.write_text("{}", encoding="utf-8")
    env_file = tmp_path / ".env"
    env_file.write_text(
        f"DEMO_MODE=false\n"
        f"FIREBASE_CREDENTIALS_PATH={cred_file}\n"
        f"FIREBASE_DATABASE_URL=https://example-default-rtdb.firebaseio.com\n",
        encoding="utf-8",
    )
    monkeypatch.delenv("DEMO_MODE", raising=False)
    fb_settings = Settings(_env_file=env_file)
    assert fb_settings.firebase_enabled is True

    monkeypatch.setattr(fb_mod.firebase_admin, "_apps", [object()])
    monkeypatch.setattr(fb_mod.fb_firestore, "client", lambda: MagicMock())
    monkeypatch.setattr(
        fb_mod.DataStore,
        "_ensure_firebase_seeded",
        lambda self: (_ for _ in ()).throw(RuntimeError("429 Quota exceeded.")),
    )

    store = fb_mod.DataStore(settings=fb_settings, local_store_path=tmp_path / "fallback.json")
    assert store.mode == "local_simulator"
    assert len(store.list_zones()) == 4


def test_local_llm_stream_generates_suggestions(client, monkeypatch: pytest.MonkeyPatch):
    import json
    from contextlib import contextmanager

    import httpx
    from app.services import llm_agent

    tc, store = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}
    admin = store.get_user_by_email(settings.DEMO_ADMIN_EMAIL)
    store.append_chat_turn(
        "basil-plan", admin["uid"], "Je cultive du basilic dans la zone B.",
        "Vérifions le drainage aussi.", suggestions=["VÉRIFIER LE RÉSERVOIR !"],
    )

    class _FakeStreamResp:
        status_code = 200

        def raise_for_status(self) -> None:
            return None

        def iter_lines(self):
            yield f"data: {json.dumps({'choices': [{'delta': {'content': 'Zone B est sèche.'}}]})}"
            yield "data: [DONE]"

    @contextmanager
    def fake_stream(method: str, url: str, json: dict, headers: dict, timeout: float):
        yield _FakeStreamResp()

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        assert json["reasoning_effort"] == "none"
        prompt = json["messages"][-1]["content"]
        assert "Je cultive du basilic" in prompt and "Zone B est sèche." in prompt
        assert "VÉRIFIER LE RÉSERVOIR !" in prompt
        req = httpx.Request("POST", url)
        return httpx.Response(
            200,
            request=req,
            json={
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": '```json\n["Arroser Zone B 30s ?", "Vérifier le réservoir", "État de Zone A"]\n```',
                        }
                    }
                ]
            },
        )

    monkeypatch.setattr(llm_agent.httpx, "stream", fake_stream)
    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=headers,
        json={
            "message": "Comment va la serre ?",
            "conversation_id": "basil-plan",
            "previous_suggestions": ["Etat de zone A!"],
        },
    ) as resp:
        assert resp.status_code == 200
        raw = "".join(resp.iter_text())

    events = _parse_sse_events(raw)
    types = [e["type"] for e in events]
    assert "suggestions_loading" in types
    assert types.index("suggestions_loading") < types.index("done")
    done_evt = events[-1]
    assert done_evt["type"] == "done"
    assert done_evt["suggestions"] == [
        "Arroser Zone B 30s ?",
    ]


def test_long_chat_preserves_transcript_and_reuses_older_summary(client, monkeypatch: pytest.MonkeyPatch):
    import json

    import httpx
    from app.services import llm_agent

    tc, store = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    get_settings.cache_clear()
    settings = get_settings()
    admin = store.get_user_by_email(settings.DEMO_ADMIN_EMAIL)
    token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {token}"}
    for turn in range(22):
        store.append_chat_turn(
            "long-chat",
            admin["uid"],
            "I am tracking rosemary in a blue tray." if turn == 0 else f"Observation {turn}",
            f"Recorded observation {turn}. " + ("Check the soil and tray drainage daily. " * 30),
        )

    summarizer_inputs = []
    suggestion_inputs = []

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        messages = json["messages"]
        if json["max_tokens"] == 420:
            summarizer_inputs.append(messages[-1]["content"])
            reply = "The grower wants to track rosemary in a blue tray and still needs drainage advice."
        elif json["max_tokens"] == 120:
            suggestion_inputs.append(messages[-1]["content"])
            reply = '["How can I improve drainage?"]'
        else:
            assert "rosemary in a blue tray" in messages[0]["content"]
            assert any(message["content"] == "Observation 21" for message in messages)
            assert not any(message["content"] == "Observation 1" for message in messages)
            reply = "Check the drain holes and record the result."
        return httpx.Response(
            200, request=httpx.Request("POST", url),
            json={"choices": [{"message": {"content": reply}}]},
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)
    response = tc.post("/api/v1/assistant/chat", headers=headers, json={
        "message": "What can I do next?", "conversation_id": "long-chat",
    })
    assert response.status_code == 200
    assert "I am tracking rosemary in a blue tray." in summarizer_inputs[0]
    assert "rosemary in a blue tray" in suggestion_inputs[0]
    assert "Observation 21" in suggestion_inputs[0]
    conversation = store.get_conversation("long-chat", admin["uid"])
    assert len(conversation["messages"]) == 46
    assert 0 < conversation["context_summary"]["covered_messages"] < 44

    summary_calls = len(summarizer_inputs)
    refreshed = tc.post("/api/v1/assistant/suggestions", headers=headers, json={
        "conversation_id": "long-chat", "language": "en",
    })
    assert refreshed.status_code == 200
    assert len(summarizer_inputs) == summary_calls
    assert "How can I improve drainage?" not in refreshed.json()["suggestions"]
    assert "rosemary in a blue tray" in json.loads(suggestion_inputs[-1])["earlier_summary"]


def test_local_llm_treatment_plan(client, monkeypatch: pytest.MonkeyPatch):
    import json

    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        req = httpx.Request("POST", url)
        return httpx.Response(
            200,
            request=req,
            json={
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": (
                                '<think>analyzing blight</think>'
                                '{"summary": "Mildiou précoce détecté sur tomate.", '
                                '"steps": ["Retirer les feuilles infectées.", "Activer la ventilation.", "Éviter l\'arrosage foliaire."]}'
                            ),
                        }
                    }
                ]
            },
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    resp = tc.post(
        "/api/v1/assistant/treatment-plan",
        headers=headers,
        json={
            "disease_label": "Tomato_blight_leaf",
            "confidence": 0.92,
            "is_healthy": False,
            "language": "fr",
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["provider"] == "lm_studio (google/gemma-4-e4b)"
    assert body["summary"] == "Mildiou précoce détecté sur tomate."
    assert len(body["steps"]) == 3


def test_firebase_auth_admin_role_fallback_by_email(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    from unittest.mock import MagicMock

    from app.core import security
    from app.core.config import Settings
    from app.core.firebase import DataStore

    cred_file = tmp_path / "sa.json"
    cred_file.write_text("{}", encoding="utf-8")
    env_file = tmp_path / ".env"
    env_file.write_text(
        f"DEMO_MODE=false\n"
        f"FIREBASE_CREDENTIALS_PATH={cred_file}\n"
        f"FIREBASE_DATABASE_URL=https://example-default-rtdb.firebaseio.com\n",
        encoding="utf-8",
    )
    monkeypatch.delenv("DEMO_MODE", raising=False)
    fb_settings = Settings(_env_file=env_file)
    store = DataStore(
        settings=Settings(_env_file=env_file, DEMO_MODE=True),
        local_store_path=tmp_path / "fallback_users.json",
    )

    mock_verify = MagicMock(
        return_value={
            "uid": "real_firebase_uid_123",
            "email": fb_settings.DEMO_ADMIN_EMAIL,
            "name": "Admin Firebase",
        }
    )
    monkeypatch.setattr(security.fb_auth, "verify_id_token", mock_verify)

    authed = security.authenticate_token("eyJ.fb.jwt", store=store, settings=fb_settings)
    assert authed.uid == "real_firebase_uid_123"
    assert authed.role == "admin"


def test_suggestions_endpoint_and_persistence(client, monkeypatch: pytest.MonkeyPatch):
    import httpx
    from app.services import llm_agent

    tc, _ = client
    monkeypatch.setenv("LLM_PROVIDER", "local")
    monkeypatch.setenv("LOCAL_LLM_MODEL", "google/gemma-4-e4b")
    get_settings.cache_clear()
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    def fake_post(url: str, json: dict, headers: dict, timeout: float):
        req = httpx.Request("POST", url)
        if json.get("max_tokens") == 120:
            return httpx.Response(
                200,
                request=req,
                json={
                    "choices": [
                        {
                            "message": {
                                "role": "assistant",
                                "content": '["Arroser zone B ?", "Vérifier ventilation", "État du réservoir"]',
                            }
                        }
                    ]
                },
            )
        return httpx.Response(
            200,
            request=req,
            json={"choices": [{"message": {"role": "assistant", "content": "Zone A est optimale."}}]},
        )

    monkeypatch.setattr(llm_agent.httpx, "post", fake_post)

    # Starter suggestions for a brand-new chat
    starter = tc.post(
        "/api/v1/assistant/suggestions",
        headers=headers,
        json={"language": "fr"},
    )
    assert starter.status_code == 200
    assert starter.json()["suggestions"] == [
        "Arroser zone B ?",
        "Vérifier ventilation",
        "État du réservoir",
    ]

    # Chat persists suggestions into stored conversation
    chat = tc.post(
        "/api/v1/assistant/chat",
        headers=headers,
        json={"message": "État de zone A ?"},
    )
    assert chat.status_code == 200
    convs = tc.get("/api/v1/assistant/conversations", headers=headers)
    assert convs.status_code == 200
    items = convs.json()["items"]
    assert len(items) == 1
    assert items[0]["suggestions"] == [
        "Arroser zone B ?",
        "Vérifier ventilation",
        "État du réservoir",
    ]


def test_raw_soil_moisture_transformation_and_predictor(client):
    from app.core.firebase import (
        _normalize_live_reading,
        raw_soil_to_moisture_percent,
        raw_soil_to_status,
    )
    from app.services.ml_predictor import get_water_predictor

    # Raw 0..4095 -> percentage (100..0) and Dry/Wet (threshold > 2800)
    assert raw_soil_to_moisture_percent(0) == 100.0
    assert raw_soil_to_moisture_percent(4095) == 0.0
    assert raw_soil_to_status(3200) == "Dry"
    assert raw_soil_to_status(1200) == "Wet"

    dry_norm = _normalize_live_reading({
        "zone_id": "zone_1",
        "sensors": {
            "temperature_c": 26.0,
            "humidity_percent": 55.0,
            "soil_moisture_raw": 3500,
            "rain_status": "No Rain",
            "gas_status": "Clean Air",
            "light_status": "Bright",
        },
        "last_updated": 1700000000000,
    })
    assert dry_norm["soil_status"] == "Dry"
    assert dry_norm["soil_moisture_raw"] == 3500
    assert abs(dry_norm["soil_moisture"] - raw_soil_to_moisture_percent(3500)) < 0.01

    wet_norm = _normalize_live_reading({
        "zone_id": "zone_1",
        "sensors": {
            "temperature_c": 26.0,
            "humidity_percent": 55.0,
            "soil_moisture_raw": 800,
            "rain_status": "No Rain",
            "gas_status": "Clean Air",
            "light_status": "Bright",
        },
        "last_updated": 1700000000000,
    })
    assert wet_norm["soil_status"] == "Wet"
    assert wet_norm["soil_moisture_raw"] == 800
    assert abs(wet_norm["soil_moisture"] - raw_soil_to_moisture_percent(800)) < 0.01

    _, store = client
    predictor = get_water_predictor()
    forecast = {
        "source": "test",
        "days": [
            {"date": "2026-12-06", "temp_max_c": 29.0, "precipitation_mm": 0.0, "et0_mm": 4.2},
        ],
    }

    store.set_live_telemetry("zone_1", dry_norm)
    dry_pred = predictor.predict_water_need("zone_1", forecast, store=store)

    store.set_live_telemetry("zone_1", wet_norm)
    wet_pred = predictor.predict_water_need("zone_1", forecast, store=store)

    assert dry_pred["today_recommended_ml"] > wet_pred["today_recommended_ml"]


def test_plant_profiles_from_hf_and_zone_management(client):
    tc, _ = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {admin_token}"}

    # 1. Plant profiles endpoint exposes all JK-TK/PlantDiseaseDetection plant types
    plants_resp = tc.get("/api/v1/telemetry/plants", headers=headers)
    assert plants_resp.status_code == 200
    plants_body = plants_resp.json()
    assert plants_body["source_model"] == "JK-TK/PlantDiseaseDetection"
    assert plants_body["count"] >= 30
    names = {item["name"] for item in plants_body["items"]}
    assert {"Tomato", "Corn", "Cassava", "Bell Pepper", "Cucumber", "Strawberry"}.issubset(names)

    tomato = next(item for item in plants_body["items"] if item["name"] == "Tomato")
    assert tomato["adult"]["water_ml_per_plant"] > tomato["child"]["water_ml_per_plant"]
    assert tomato["child"]["photoperiod_hours"] >= tomato["adult"]["photoperiod_hours"]

    # 2. Admin upsert zone with plant type, plant count, and stage persists in DB
    upsert_resp = tc.put(
        "/api/v1/admin/zones/zone_5",
        headers=headers,
        json={
            "name": "Zone 5 Corn Bay",
            "description": "High-canopy sweet corn",
            "species": "Corn",
            "plant_count": 22,
            "growth_stage": "ADULT",
            "is_active": True,
        },
    )
    assert upsert_resp.status_code == 200
    z5 = upsert_resp.json()["zone"]
    assert z5["species_name"] == "Corn"
    assert z5["plant_count"] == 22
    assert z5["growth_stage"] == "ADULT"
    assert z5["plant_profile"]["name"] == "Corn"

    # 3. Stage PATCH persists CHILD/ADULT update for zone
    stage_resp = tc.patch(
        "/api/v1/telemetry/zones/zone_5/stage",
        headers=headers,
        json={"growth_stage": "CHILD"},
    )
    assert stage_resp.status_code == 200
    assert stage_resp.json()["zone"]["growth_stage"] == "CHILD"

    # 4. Water predictor uses zone plant count & DB child/adult stage profile
    child_pred = tc.post(
        "/api/v1/ml/predict-water-need",
        headers=headers,
        json={"zone_id": "zone_5", "growth_stage": "CHILD", "execute_now": False},
    )
    adult_pred = tc.post(
        "/api/v1/ml/predict-water-need",
        headers=headers,
        json={"zone_id": "zone_5", "growth_stage": "ADULT", "execute_now": False},
    )
    assert child_pred.status_code == 200 and adult_pred.status_code == 200
    assert adult_pred.json()["species"] == "Corn"
    assert adult_pred.json()["plant_count"] == 22
    assert adult_pred.json()["today_recommended_ml"] > child_pred.json()["today_recommended_ml"]

    # 5. Admin regenerate endpoint generates & saves custom/HF profiles
    gen_resp = tc.post(
        "/api/v1/admin/plants/generate",
        headers=headers,
        json={"use_llm": False, "plant_type": "Spinach"},
    )
    assert gen_resp.status_code == 200
    assert gen_resp.json()["items"][0]["name"] == "Spinach"


def test_conversation_get_and_delete_endpoints(client):
    tc, _ = client
    settings = get_settings()
    token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    headers = {"Authorization": f"Bearer {token}"}

    # Stream a turn to create and persist a conversation
    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=headers,
        json={"message": "What is the status of zone 1?", "zone_id": "zone_1"},
    ) as resp:
        assert resp.status_code == 200
        raw = "".join(resp.iter_text())

    events = _parse_sse_events(raw)
    done = events[-1]
    assert done["type"] == "done"
    conv_id = done["conversation_id"]
    assert isinstance(done["suggestions"], list) and len(done["suggestions"]) > 0

    fetched = tc.get(f"/api/v1/assistant/conversations/{conv_id}", headers=headers)
    assert fetched.status_code == 200
    assert fetched.json()["id"] == conv_id
    assert len(fetched.json()["messages"]) == 2

    deleted = tc.delete(f"/api/v1/assistant/conversations/{conv_id}", headers=headers)
    assert deleted.status_code == 200
    assert deleted.json()["deleted"] is True

    after = tc.get(f"/api/v1/assistant/conversations/{conv_id}", headers=headers)
    assert after.status_code == 404


def test_chat_conversations_isolated_per_user(client):
    tc, _ = client
    settings = get_settings()
    admin_token = _login(tc, settings.DEMO_ADMIN_EMAIL, settings.DEMO_ADMIN_PASSWORD)
    user_token = _login(tc, "exploitant@greencare.tn", "Exploitant2026!")
    admin_headers = {"Authorization": f"Bearer {admin_token}"}
    user_headers = {"Authorization": f"Bearer {user_token}"}

    # User creates a chat conversation
    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=user_headers,
        json={"message": "User private zone question", "zone_id": "zone_1"},
    ) as resp:
        assert resp.status_code == 200
        user_conv_id = _parse_sse_events("".join(resp.iter_text()))[-1]["conversation_id"]

    # Admin creates their own chat conversation
    with tc.stream(
        "POST",
        "/api/v1/assistant/chat/stream",
        headers=admin_headers,
        json={"message": "Admin private zone question", "zone_id": "zone_2"},
    ) as resp:
        assert resp.status_code == 200
        admin_conv_id = _parse_sse_events("".join(resp.iter_text()))[-1]["conversation_id"]

    assert user_conv_id != admin_conv_id

    # Admin only sees Admin chats; User only sees User chats
    admin_list = tc.get("/api/v1/assistant/conversations", headers=admin_headers).json()["items"]
    user_list = tc.get("/api/v1/assistant/conversations", headers=user_headers).json()["items"]
    assert {c["id"] for c in admin_list} == {admin_conv_id}
    assert {c["id"] for c in user_list} == {user_conv_id}

    # Cross-user GET and DELETE are rejected with 404
    assert tc.get(f"/api/v1/assistant/conversations/{user_conv_id}", headers=admin_headers).status_code == 404
    assert tc.delete(f"/api/v1/assistant/conversations/{user_conv_id}", headers=admin_headers).status_code == 404
    assert tc.get(f"/api/v1/assistant/conversations/{admin_conv_id}", headers=user_headers).status_code == 404
    assert tc.delete(f"/api/v1/assistant/conversations/{admin_conv_id}", headers=user_headers).status_code == 404

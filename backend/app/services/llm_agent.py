"""Agronomist LLM Agent supporting LM Studio (local), google-genai, and rule fallback."""

from __future__ import annotations

import json
import logging
import re
import time
import uuid
from typing import Any

import httpx

from app.core.config import Settings, get_settings
from app.core.firebase import DataStore, get_datastore

try:
    from google import genai
    from google.genai import types as genai_types
except Exception:  # pragma: no cover
    genai = None
    genai_types = None

logger = logging.getLogger(__name__)

VALID_ACTUATORS = {"pump", "roof_hatch", "ventilation", "led_lights"}

ANOMALY_GUIDANCE: dict[str, str] = {
    "Tomato_blight_leaf": "Fungal blight: remove affected leaves, avoid overhead watering, increase ventilation to lower humidity.",
    "Tomato_bacterial_wilt": "Bacterial wilt: isolate affected plants, avoid waterlogging, sanitize tools to prevent spread.",
    "Tomato_Brown_Spots": "Fungal/bacterial leaf spot: keep foliage dry, improve air circulation, apply copper-based treatment if spreading.",
    "Tomato_leaf_mosaic_virus": "Viral infection: isolate infected plants, disinfect hands/tools, control insect vectors.",
    "Tomato_leaf_yellow_virus": "Yellow leaf curl virus: control whitefly vectors, remove severely symptomatic plants, avoid stress.",
    "Corn_Gray_leaf_spot": "Fungal gray leaf spot: increase ventilation, avoid late-day irrigation, remove severely affected lower leaves.",
    "Corn_Mildew": "Downy mildew: reduce relative humidity via ventilation, avoid wetting foliage.",
    "Corn_rust_leaf": "Common rust: lower leaf wetness duration, ensure strong airflow and balanced nutrition.",
    "Corn_leaf_blight": "Leaf blight: avoid excess canopy moisture, improve airflow, remove heavily blighted tissue.",
    "Cassava_Bacterial_Blight": "Bacterial blight: remove infected shoots, reduce humidity/splashing water, sanitize tools.",
    "Cassava_Mosaic": "Cassava mosaic virus: rogue infected plants if severe and control whitefly vectors.",
    "Cassava_Root_Rot": "Root rot risk: halt or reduce irrigation immediately and check drainage.",
}


def trigger_irrigation(
    store: DataStore,
    zone_id: str,
    duration_seconds: int = 30,
) -> dict[str, Any]:
    """Activate the zone irrigation pump in RTDB with safety checks and auto-cutoff."""
    telemetry = store.get_live_telemetry(zone_id)
    if not telemetry:
        return {"executed": False, "zone_id": zone_id, "error": f"Zone '{zone_id}' not found"}

    tank_level = float(telemetry.get("water_tank_level", 0.0))
    if tank_level < 15.0:
        return {
            "executed": False,
            "zone_id": zone_id,
            "error": f"Irrigation blocked: water tank level is critically low ({tank_level:.1f}% < 15%).",
        }

    safe_sec = max(5, min(90, int(duration_seconds)))
    now = int(time.time())
    updated = store.update_actuator(
        zone_id,
        "pump",
        {
            "state": True,
            "auto_cutoff_sec": safe_sec,
            "is_auto": False,
            "is_emergency": False,
            "started_at": now,
        },
    )
    store.append_anomaly_log(
        {
            "zone_id": zone_id,
            "plant_id": "zone_manifold",
            "anomaly_type": "AGRONOMIST_IRRIGATION_ACTION",
            "confidence": 1.0,
            "timestamp": now,
            "user_action_taken": f"PUMP_TRIGGERED_{safe_sec}S",
        }
    )
    return {
        "executed": True,
        "tool": "trigger_irrigation",
        "zone_id": zone_id,
        "duration_seconds": safe_sec,
        "pump_state": updated,
    }


def set_actuator_state(
    store: DataStore,
    zone_id: str,
    actuator: str,
    state: bool,
) -> dict[str, Any]:
    """Set a greenhouse actuator state (roof_hatch, ventilation, led_lights, or pump)."""
    if actuator not in VALID_ACTUATORS:
        return {"executed": False, "error": f"Invalid actuator '{actuator}'"}
    if actuator == "pump" and state:
        return trigger_irrigation(store, zone_id=zone_id, duration_seconds=30)

    payload: dict[str, Any] = {"state": bool(state)}
    if actuator == "pump" and not state:
        payload["started_at"] = None
    updated = store.update_actuator(zone_id, actuator, payload)
    return {
        "executed": True,
        "tool": "set_actuator_state",
        "zone_id": zone_id,
        "actuator": actuator,
        "state": bool(state),
        "actuator_state": updated,
    }


def _build_context_snapshot(store: DataStore, zone_id: str) -> dict[str, Any]:
    live = store.get_live_telemetry(zone_id) or {}
    actuators = store.get_actuators(zone_id) or {}
    zone_meta = store.get_zone(zone_id) or {"id": zone_id, "name": zone_id, "species": "Unknown", "growth_stage": "ADULT"}
    anomalies = [
        {"id": aid, **a}
        for aid, a in store.get_active_anomalies().items()
        if a.get("zone_id") == zone_id and not a.get("acknowledged", False)
    ]
    snapshot: dict[str, Any] = {
        "zone": zone_meta,
        "live_telemetry": live,
        "actuators": actuators,
        "active_anomalies": anomalies,
    }
    if anomalies:
        guidance = {
            a["anomaly_type"]: ANOMALY_GUIDANCE[a["anomaly_type"]]
            for a in anomalies
            if a.get("anomaly_type") in ANOMALY_GUIDANCE
        }
        if guidance:
            snapshot["disease_guidance"] = guidance
    return snapshot


def _is_french(text: str) -> bool:
    fr_markers = (
        "bonjour",
        "salut",
        "arrose",
        "arroser",
        "serre",
        "plante",
        "humidité",
        "température",
        "pompe",
        "toit",
        "aération",
        "lumière",
        "faut-il",
        "quel",
        "quelle",
        "merci",
        "oui",
        "etat",
        "état",
    )
    lower = text.lower()
    return any(tok in lower for tok in fr_markers)


def _run_fallback_agronomist(
    message: str,
    zone_id: str,
    ctx: dict[str, Any],
    store: DataStore,
) -> tuple[str, list[dict[str, Any]], dict[str, Any] | None]:
    lower = message.lower()
    fr = _is_french(message)
    live = ctx["live_telemetry"]
    zone_name = ctx["zone"].get("name", zone_id)
    moisture = float(live.get("soil_moisture", 0.0))
    temp = float(live.get("temperature", 0.0))
    humidity = float(live.get("air_humidity", 0.0))
    tank = float(live.get("water_tank_level", 0.0))
    lux = float(live.get("luminosity", 0.0))
    co_ppm = float(live.get("co_level", 0.0))
    raining = bool(live.get("rain", False))
    anomalies = ctx["active_anomalies"]

    tool_calls: list[dict[str, Any]] = []
    action_suggested: dict[str, Any] | None = None

    irrigate_intent = any(
        kw in lower
        for kw in ("arrose", "irrigate", "water", "irrigation", "pompe", "pump", "hydrate")
    ) and not any(neg in lower for neg in ("don't", "do not", "pas ", "stop", "arrête", "arrete"))

    stop_pump_intent = any(kw in lower for kw in ("stop pump", "arrête la pompe", "arrete la pompe", "coupe la pompe"))

    dur_match = re.search(r"\b(\d{1,3})\s*(?:s|sec|secs|second|seconds|seconde|secondes)\b", lower)
    duration_sec = int(dur_match.group(1)) if dur_match else 30

    if stop_pump_intent:
        res = set_actuator_state(store, zone_id, "pump", False)
        tool_calls.append(res)
        action_suggested = {"type": "PUMP_STOPPED", "zone_id": zone_id}
        reply = (
            f"Pompe arrêtée sur {zone_name}. Humidité du sol actuelle : {moisture:.1f}%."
            if fr
            else f"Pump stopped on {zone_name}. Current soil moisture is {moisture:.1f}%."
        )
        return reply, tool_calls, action_suggested

    if irrigate_intent:
        res = trigger_irrigation(store, zone_id=zone_id, duration_seconds=duration_sec)
        tool_calls.append(res)
        if res.get("executed"):
            action_suggested = {
                "type": "IRRIGATION_TRIGGERED",
                "zone_id": zone_id,
                "duration_seconds": res["duration_seconds"],
            }
            reply = (
                f"Irrigation lancée sur {zone_name} pendant {res['duration_seconds']}s "
                f"(arrêt automatique activé). Humidité actuelle du sol : {moisture:.1f}%, "
                f"réservoir d'eau : {tank:.1f}%."
                if fr
                else f"Irrigation triggered on {zone_name} for {res['duration_seconds']}s "
                f"(safety auto-cutoff armed). Current soil moisture: {moisture:.1f}%, "
                f"water tank: {tank:.1f}%."
            )
        else:
            reply = res.get("error", "Unable to start irrigation.")
        return reply, tool_calls, action_suggested

    if any(kw in lower for kw in ("ventilation", "aération", "aeration", "vents", "aérer")):
        turn_on = not any(kw in lower for kw in ("off", "éteins", "eteins", "ferme", "stop"))
        res = set_actuator_state(store, zone_id, "ventilation", turn_on)
        tool_calls.append(res)
        action_suggested = {"type": "VENTILATION_SET", "zone_id": zone_id, "state": turn_on}
        reply = (
            f"Ventilation {'activée' if turn_on else 'désactivée'} sur {zone_name} "
            f"(T° {temp:.1f}°C, humidité air {humidity:.1f}%)."
            if fr
            else f"Ventilation turned {'ON' if turn_on else 'OFF'} in {zone_name} "
            f"(Temp {temp:.1f}°C, air humidity {humidity:.1f}%)."
        )
        return reply, tool_calls, action_suggested

    # General agronomic status summary
    if fr:
        parts = [
            f"État en direct pour {zone_name} ({ctx['zone'].get('species', '')}, stade {ctx['zone'].get('growth_stage', '')}) :",
            f"• Humidité du sol : {moisture:.1f}% ({'sec — irrigation recommandée' if moisture < 40 else 'optimale' if moisture <= 72 else 'saturé'})",
            f"• Microclimat : {temp:.1f}°C, {humidity:.1f}% HR, {lux:.0f} Lux, CO {co_ppm:.0f} ppm, Pluie : {'Oui' if raining else 'Non'}",
            f"• Réservoir d'eau : {tank:.1f}%",
        ]
        if anomalies:
            names = ", ".join(a.get("anomaly_type", "Anomalie") for a in anomalies)
            parts.append(f"• Alertes actives : {names}. Surveillez l'humidité foliaire et évitez l'arrosage excessif.")
        if moisture < 40 and tank >= 15:
            parts.append("Souhaitez-vous que je lance un cycle d'arrosage de 30s ?")
        reply = "\n".join(parts)
    else:
        parts = [
            f"Live agronomic briefing for {zone_name} ({ctx['zone'].get('species', '')}, stage {ctx['zone'].get('growth_stage', '')}):",
            f"• Soil moisture: {moisture:.1f}% ({'dry — irrigation recommended' if moisture < 40 else 'optimal' if moisture <= 72 else 'saturated'})",
            f"• Microclimate: {temp:.1f}°C, {humidity:.1f}% RH, {lux:.0f} Lux, CO {co_ppm:.0f} ppm, Rain: {'Yes' if raining else 'No'}",
            f"• Water tank: {tank:.1f}%",
        ]
        if anomalies:
            names = ", ".join(a.get("anomaly_type", "Anomaly") for a in anomalies)
            parts.append(f"• Active CV alerts: {names}. Keep foliage dry and maintain good ventilation.")
        if moisture < 40 and tank >= 15:
            parts.append("Would you like me to run a 30s irrigation cycle?")
        reply = "\n".join(parts)

    return reply, tool_calls, action_suggested


def _build_system_instruction(ctx: dict[str, Any]) -> str:
    """Build the system instruction with live greenhouse context."""
    return (
        "You are GreenCare AI Agronomist. Reply concisely in the user's language (French or English). "
        "Use the live greenhouse telemetry below. Only call trigger_irrigation when the user asks to irrigate "
        "or explicitly confirms watering, and never exceed 90s.\n"
        f"LIVE CONTEXT:\n{json.dumps(ctx, ensure_ascii=False)}"
    )


def _get_recent_history_messages(
    store: DataStore,
    conv_id: str | None,
    user_id: str,
    max_turns: int,
) -> list[dict[str, str]]:
    """Return the most recent user/assistant turns as OpenAI-style chat messages."""
    if not conv_id or max_turns <= 0:
        return []
    conv = store.get_conversation(conv_id, user_id)
    if not conv:
        return []
    messages: list[dict[str, str]] = []
    for item in conv.get("messages", []):
        text = str(item.get("text") or "").strip()
        if not text:
            continue
        sender = str(item.get("sender") or "").upper()
        role = "user" if sender == "USER" else "assistant" if sender == "ASSISTANT" else None
        if role:
            messages.append({"role": role, "content": text})
    return messages[-(max_turns * 2) :]


def _coerce_bool(value: Any, default: bool = False) -> bool:
    """Coerce tool argument booleans safely, including string representations."""
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        lowered = value.strip().lower()
        if lowered in {"true", "1", "yes", "on"}:
            return True
        if lowered in {"false", "0", "no", "off"}:
            return False
        return default
    if value is None:
        return default
    return bool(value)


def _execute_tool_call(
    ds: DataStore,
    zone_id: str,
    name: str,
    args: dict[str, Any],
) -> tuple[dict[str, Any], dict[str, Any] | None]:
    """Execute a validated greenhouse actuator tool call and return its result + action payload."""
    target_zone = str(args.get("zone_id") or zone_id)
    if name == "trigger_irrigation":
        try:
            duration = int(args.get("duration_seconds", 30))
        except (TypeError, ValueError):
            duration = 30
        res = trigger_irrigation(ds, zone_id=target_zone, duration_seconds=duration)
        action = (
            {
                "type": "IRRIGATION_TRIGGERED",
                "zone_id": res["zone_id"],
                "duration_seconds": res["duration_seconds"],
            }
            if res.get("executed")
            else None
        )
        return res, action

    if name == "set_actuator_state":
        actuator = str(args.get("actuator") or "ventilation")
        state = _coerce_bool(args.get("state"), default=False)
        res = set_actuator_state(ds, zone_id=target_zone, actuator=actuator, state=state)
        action = (
            {
                "type": "ACTUATOR_UPDATED",
                "zone_id": res["zone_id"],
                "actuator": res["actuator"],
                "state": res["state"],
            }
            if res.get("executed")
            else None
        )
        return res, action

    return {"executed": False, "error": f"Unknown tool '{name}'"}, None


def _strip_thinking_tags(text: str) -> str:
    """Remove <think>...</think> reasoning blocks emitted by some local models."""
    return re.sub(r"<think>.*?</think>", "", text, flags=re.DOTALL | re.IGNORECASE).strip()


def _summarize_tool_results(tool_results: list[dict[str, Any]], fr: bool) -> str:
    """Synthesize a concise confirmation message when tools ran without a follow-up LLM text."""
    parts: list[str] = []
    for res in tool_results:
        if res.get("executed"):
            tool_name = res.get("tool")
            z_id = res.get("zone_id", "")
            if tool_name == "trigger_irrigation":
                sec = res.get("duration_seconds", 30)
                parts.append(
                    f"Irrigation lancée sur {z_id} pendant {sec}s."
                    if fr
                    else f"Irrigation triggered on {z_id} for {sec}s."
                )
            elif tool_name == "set_actuator_state":
                act = res.get("actuator", "actuator")
                state_txt = ("activé" if res.get("state") else "désactivé") if fr else ("ON" if res.get("state") else "OFF")
                parts.append(f"{act} {state_txt} ({z_id}).")
        elif res.get("error"):
            parts.append(str(res["error"]))
    return " ".join(parts).strip()


def _openai_tool_schemas() -> list[dict[str, Any]]:
    """OpenAI-compatible tool declarations for LM Studio."""
    return [
        {
            "type": "function",
            "function": {
                "name": "trigger_irrigation",
                "description": "Activate the greenhouse water pump for a specific zone with safety auto-cutoff.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "zone_id": {"type": "string", "description": "Target zone ID e.g. zone_1"},
                        "duration_seconds": {"type": "integer", "description": "Pump duration in seconds (5-90)"},
                    },
                    "required": ["zone_id", "duration_seconds"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "set_actuator_state",
                "description": "Toggle roof_hatch, ventilation, led_lights, or pump for a greenhouse zone.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "zone_id": {"type": "string"},
                        "actuator": {"type": "string", "enum": ["roof_hatch", "ventilation", "led_lights", "pump"]},
                        "state": {"type": "boolean"},
                    },
                    "required": ["zone_id", "actuator", "state"],
                },
            },
        },
    ]


def _run_local_agronomist(
    message: str,
    zone_id: str,
    ctx: dict[str, Any],
    history: list[dict[str, str]],
    ds: DataStore,
    cfg: Settings,
) -> tuple[str, list[dict[str, Any]], dict[str, Any] | None, str | None]:
    """Query a local OpenAI-compatible LM Studio server with optional tool calling."""
    base_url = cfg.LOCAL_LLM_BASE_URL.strip().rstrip("/")
    if not base_url:
        return "", [], None, None

    url = f"{base_url}/chat/completions"
    headers = {"Content-Type": "application/json"}
    if cfg.LOCAL_LLM_API_KEY.strip():
        headers["Authorization"] = f"Bearer {cfg.LOCAL_LLM_API_KEY.strip()}"

    messages: list[dict[str, Any]] = [
        {"role": "system", "content": _build_system_instruction(ctx)},
        *history,
        {"role": "user", "content": message},
    ]
    payload: dict[str, Any] = {
        "model": cfg.LOCAL_LLM_MODEL,
        "messages": messages,
        "temperature": 0.3,
        "tools": _openai_tool_schemas(),
        "tool_choice": "auto",
    }

    try:
        resp = httpx.post(url, json=payload, headers=headers, timeout=cfg.LOCAL_LLM_TIMEOUT_SECONDS)
        if resp.status_code == 400:
            # Some GGUF chat templates reject OpenAI tool schemas; retry plain chat.
            plain_payload = {
                "model": cfg.LOCAL_LLM_MODEL,
                "messages": messages,
                "temperature": 0.3,
            }
            resp = httpx.post(url, json=plain_payload, headers=headers, timeout=cfg.LOCAL_LLM_TIMEOUT_SECONDS)
        resp.raise_for_status()
        data = resp.json()
    except (httpx.HTTPError, ValueError) as exc:
        logger.warning("Local LLM request failed: %s", exc)
        return "", [], None, None

    choices = data.get("choices") or []
    if not choices:
        return "", [], None, None

    assistant_msg = choices[0].get("message") or {}
    raw_tool_calls = assistant_msg.get("tool_calls") or []
    provider = f"lm_studio ({cfg.LOCAL_LLM_MODEL})"

    if raw_tool_calls:
        tool_results: list[dict[str, Any]] = []
        executed_raw_calls: list[dict[str, Any]] = []
        action_suggested: dict[str, Any] | None = None

        for tc in raw_tool_calls:
            fn = tc.get("function") or {}
            fn_name = str(fn.get("name") or "")
            raw_args = fn.get("arguments")
            if isinstance(raw_args, dict):
                args = raw_args
            elif isinstance(raw_args, str):
                try:
                    parsed = json.loads(raw_args)
                    args = parsed if isinstance(parsed, dict) else {}
                except ValueError:
                    logger.warning("Skipping malformed tool call arguments for %s", fn_name)
                    continue
            elif raw_args is None:
                args = {}
            else:
                continue

            res, action = _execute_tool_call(ds, zone_id, fn_name, args)
            tool_results.append(res)
            executed_raw_calls.append(tc)
            if action is not None:
                action_suggested = action

        if executed_raw_calls:
            followup_messages: list[dict[str, Any]] = [
                *messages,
                {
                    "role": "assistant",
                    "content": assistant_msg.get("content") or "",
                    "tool_calls": executed_raw_calls,
                },
            ]
            for idx, (tc, res) in enumerate(zip(executed_raw_calls, tool_results)):
                followup_messages.append(
                    {
                        "role": "tool",
                        "tool_call_id": str(tc.get("id") or f"call_{idx}"),
                        "content": json.dumps(res, ensure_ascii=False),
                    }
                )
            followup_messages.append(
                {
                    "role": "user",
                    "content": "Summarize the executed tool results concisely for the user.",
                }
            )
            reply = ""
            try:
                followup_resp = httpx.post(
                    url,
                    json={
                        "model": cfg.LOCAL_LLM_MODEL,
                        "messages": followup_messages,
                        "temperature": 0.3,
                    },
                    headers=headers,
                    timeout=cfg.LOCAL_LLM_TIMEOUT_SECONDS,
                )
                followup_resp.raise_for_status()
                followup_data = followup_resp.json()
                followup_choices = followup_data.get("choices") or []
                if followup_choices:
                    raw_text = (followup_choices[0].get("message") or {}).get("content") or ""
                    reply = _strip_thinking_tags(str(raw_text))
            except (httpx.HTTPError, ValueError) as exc:
                logger.warning("Local LLM tool follow-up failed: %s", exc)

            if not reply:
                reply = _summarize_tool_results(tool_results, fr=_is_french(message))
            return reply, tool_results, action_suggested, provider

    reply = _strip_thinking_tags(str(assistant_msg.get("content") or ""))
    if not reply:
        return "", [], None, None
    return reply, [], None, provider


def _run_gemini_agronomist(
    message: str,
    zone_id: str,
    ctx: dict[str, Any],
    ds: DataStore,
    cfg: Settings,
) -> tuple[str, list[dict[str, Any]], dict[str, Any] | None, str | None]:
    """Query Google Gemini API with native actuator function calling."""
    if not cfg.GEMINI_API_KEY or genai is None or genai_types is None:
        return "", [], None, None

    try:
        client = genai.Client(api_key=cfg.GEMINI_API_KEY)
        irrigation_decl = genai_types.FunctionDeclaration(
            name="trigger_irrigation",
            description="Activate the greenhouse water pump for a specific zone with safety auto-cutoff.",
            parameters=genai_types.Schema(
                type=genai_types.Type.OBJECT,
                properties={
                    "zone_id": genai_types.Schema(type=genai_types.Type.STRING, description="Target zone ID e.g. zone_1"),
                    "duration_seconds": genai_types.Schema(type=genai_types.Type.INTEGER, description="Pump duration in seconds (5-90)"),
                },
                required=["zone_id", "duration_seconds"],
            ),
        )
        actuator_decl = genai_types.FunctionDeclaration(
            name="set_actuator_state",
            description="Toggle roof_hatch, ventilation, or led_lights for a greenhouse zone.",
            parameters=genai_types.Schema(
                type=genai_types.Type.OBJECT,
                properties={
                    "zone_id": genai_types.Schema(type=genai_types.Type.STRING),
                    "actuator": genai_types.Schema(type=genai_types.Type.STRING, enum=["roof_hatch", "ventilation", "led_lights", "pump"]),
                    "state": genai_types.Schema(type=genai_types.Type.BOOLEAN),
                },
                required=["zone_id", "actuator", "state"],
            ),
        )
        system_instruction = _build_system_instruction(ctx)
        config = genai_types.GenerateContentConfig(
            system_instruction=system_instruction,
            tools=[genai_types.Tool(function_declarations=[irrigation_decl, actuator_decl])],
            temperature=0.3,
        )
        response = client.models.generate_content(
            model=cfg.GEMINI_MODEL,
            contents=message,
            config=config,
        )

        function_calls = getattr(response, "function_calls", None) or []
        tool_calls: list[dict[str, Any]] = []
        action_suggested: dict[str, Any] | None = None
        if function_calls:
            for fc in function_calls:
                args = dict(fc.args or {})
                res, action = _execute_tool_call(ds, zone_id, str(fc.name), args)
                tool_calls.append(res)
                if action is not None:
                    action_suggested = action
            followup = client.models.generate_content(
                model=cfg.GEMINI_MODEL,
                contents=(
                    f"User said: {message}\n"
                    f"Tool execution results: {json.dumps(tool_calls)}\n"
                    "Write a concise final confirmation reply for the user."
                ),
                config=genai_types.GenerateContentConfig(system_instruction=system_instruction),
            )
            reply = (followup.text or "").strip() or _summarize_tool_results(tool_calls, fr=_is_french(message))
        else:
            reply = (response.text or "").strip()

        if reply:
            return reply, tool_calls, action_suggested, f"gemini ({cfg.GEMINI_MODEL})"
    except Exception as exc:
        logger.warning("Gemini request failed: %s", exc)
    return "", [], None, None


def chat_with_agronomist(
    message: str,
    user_id: str,
    zone_id: str = "zone_1",
    conversation_id: str | None = None,
    store: DataStore | None = None,
    settings: Settings | None = None,
) -> dict[str, Any]:
    """Process a user query with live RTDB context and actuator tool-calling."""
    ds = store or get_datastore()
    cfg = settings or get_settings()
    conv_id = conversation_id or f"conv_{uuid.uuid4().hex[:10]}"
    ctx = _build_context_snapshot(ds, zone_id)
    history = _get_recent_history_messages(ds, conversation_id, user_id, cfg.LOCAL_LLM_HISTORY_TURNS)

    reply = ""
    tool_calls: list[dict[str, Any]] = []
    action_suggested: dict[str, Any] | None = None
    provider = "local_agronomist"

    mode = cfg.LLM_PROVIDER.lower().strip()
    if mode == "local":
        reply, tool_calls, action_suggested, p = _run_local_agronomist(message, zone_id, ctx, history, ds, cfg)
        if p:
            provider = p
    elif mode == "gemini":
        reply, tool_calls, action_suggested, p = _run_gemini_agronomist(message, zone_id, ctx, ds, cfg)
        if p:
            provider = p
    elif mode == "auto":
        if cfg.LOCAL_LLM_BASE_URL.strip():
            reply, tool_calls, action_suggested, p = _run_local_agronomist(message, zone_id, ctx, history, ds, cfg)
            if p:
                provider = p
        if not reply and cfg.GEMINI_API_KEY.strip():
            reply, tool_calls, action_suggested, p = _run_gemini_agronomist(message, zone_id, ctx, ds, cfg)
            if p:
                provider = p

    if not reply:
        reply, tool_calls, action_suggested = _run_fallback_agronomist(message, zone_id, ctx, ds)

    ds.append_chat_turn(
        conv_id=conv_id,
        user_id=user_id,
        user_msg=message,
        assistant_msg=reply,
        action_suggested=action_suggested,
    )

    return {
        "conversation_id": conv_id,
        "zone_id": zone_id,
        "provider": provider,
        "reply": reply,
        "tool_calls": tool_calls,
        "action_suggested": action_suggested,
        "live_context": _build_context_snapshot(ds, zone_id),
    }

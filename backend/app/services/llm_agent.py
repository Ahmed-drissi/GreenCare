"""Agronomist LLM Agent using google-genai with RTDB actuator tool calling."""

from __future__ import annotations

import json
import re
import time
import uuid
from typing import Any

from app.core.config import Settings, get_settings
from app.core.firebase import DataStore, get_datastore

try:
    from google import genai
    from google.genai import types as genai_types
except Exception:  # pragma: no cover
    genai = None
    genai_types = None


VALID_ACTUATORS = {"pump", "roof_hatch", "ventilation", "led_lights"}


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
    return {
        "zone": zone_meta,
        "live_telemetry": live,
        "actuators": actuators,
        "active_anomalies": anomalies,
    }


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

    reply = ""
    tool_calls: list[dict[str, Any]] = []
    action_suggested: dict[str, Any] | None = None
    provider = "local_agronomist"

    if cfg.GEMINI_API_KEY and genai is not None and genai_types is not None:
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
            system_instruction = (
                "You are GreenCare AI Agronomist. Reply concisely in the user's language (French or English). "
                "Use the live greenhouse telemetry below. Only call trigger_irrigation when the user asks to irrigate "
                "or explicitly confirms watering, and never exceed 90s.\n"
                f"LIVE CONTEXT:\n{json.dumps(ctx, ensure_ascii=False)}"
            )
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
            if function_calls:
                tool_results: list[dict[str, Any]] = []
                for fc in function_calls:
                    args = dict(fc.args or {})
                    if fc.name == "trigger_irrigation":
                        res = trigger_irrigation(
                            ds,
                            zone_id=str(args.get("zone_id", zone_id)),
                            duration_seconds=int(args.get("duration_seconds", 30)),
                        )
                        tool_results.append(res)
                        if res.get("executed"):
                            action_suggested = {
                                "type": "IRRIGATION_TRIGGERED",
                                "zone_id": res["zone_id"],
                                "duration_seconds": res["duration_seconds"],
                            }
                    elif fc.name == "set_actuator_state":
                        res = set_actuator_state(
                            ds,
                            zone_id=str(args.get("zone_id", zone_id)),
                            actuator=str(args.get("actuator", "ventilation")),
                            state=bool(args.get("state", False)),
                        )
                        tool_results.append(res)
                        if res.get("executed"):
                            action_suggested = {
                                "type": "ACTUATOR_UPDATED",
                                "zone_id": res["zone_id"],
                                "actuator": res["actuator"],
                                "state": res["state"],
                            }
                tool_calls = tool_results
                followup = client.models.generate_content(
                    model=cfg.GEMINI_MODEL,
                    contents=(
                        f"User said: {message}\n"
                        f"Tool execution results: {json.dumps(tool_results)}\n"
                        "Write a concise final confirmation reply for the user."
                    ),
                    config=genai_types.GenerateContentConfig(system_instruction=system_instruction),
                )
                reply = (followup.text or "").strip()
            else:
                reply = (response.text or "").strip()

            if reply:
                provider = f"gemini ({cfg.GEMINI_MODEL})"
        except Exception:
            reply = ""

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

import React, { useEffect, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { onValue, ref } from "firebase/database";
import {
  AlertTriangle,
  Bot,
  CloudRain,
  Droplet,
  Fan,
  Flame,
  Lightbulb,
  PanelTopOpen,
  Send,
  Sun,
} from "lucide-react";
import { isFirebaseConfigured, rtdb } from "@/firebase/config";
import {
  API_BASE_URL,
  DEMO_TOKEN_STORAGE_KEY,
  fetchLiveSnapshotApi,
  getApiErrorMessage,
  sendAssistantChatApi,
  updateActuatorApi,
} from "@/services/api";
import type { ChatResponse, LiveSnapshot, LiveTelemetryReading, ZoneActuators, ZoneMeta } from "@/types/greencare";
import { LiveGauges } from "@/components/LiveGauges";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { cn, formatUnixTime } from "@/lib/utils";

function parseRtdbZonesSnapshot(
  rawZones: Record<string, any>,
  fallbackZones: ZoneMeta[] = []
): {
  zones: ZoneMeta[];
  live_telemetry: Record<string, LiveTelemetryReading>;
  actuators: Record<string, ZoneActuators>;
} {
  const fallbackById = new Map(fallbackZones.map((z) => [z.id, z]));
  const zones: ZoneMeta[] = [];
  const live_telemetry: Record<string, LiveTelemetryReading> = {};
  const actuators: Record<string, ZoneActuators> = {};

  for (const [zid, zdoc] of Object.entries(rawZones || {})) {
    if (!zdoc || typeof zdoc !== "object") continue;
    const live = zdoc.live && typeof zdoc.live === "object" ? zdoc.live : zdoc;
    const fb = fallbackById.get(zid);
    const lu = Number(live.last_updated || zdoc.created_at || 0);
    const luSec = lu > 1e12 ? Math.floor(lu / 1000) : lu;

    zones.push({
      id: zid,
      name: zdoc.name || live.zone_name || fb?.name || zid,
      location: zdoc.location || zdoc.description || fb?.location || "Serre Chott Mariem",
      species: zdoc.species || fb?.species || "Tomato",
      species_name: zdoc.species || fb?.species_name || fb?.species || "Tomato",
      growth_stage: zdoc.growth_stage || fb?.growth_stage || "CHILD",
      plant_count: Number(zdoc.plant_count ?? fb?.plant_count ?? 10),
      created_at: fb?.created_at || luSec,
      plant_profile: fb?.plant_profile,
    });

    const sensors = live.sensors;
    if (sensors && typeof sensors === "object") {
      const hasRawSoil =
        sensors.soil_moisture_raw !== undefined && sensors.soil_moisture_raw !== null;
      const soilRawClamped = hasRawSoil
        ? Math.max(0, Math.min(4095, Number(sensors.soil_moisture_raw)))
        : null;
      const soilStatusRaw = String(sensors.soil_status || "").trim();
      const soilStatus =
        soilRawClamped !== null
          ? soilRawClamped > 2800
            ? "Dry"
            : "Wet"
          : soilStatusRaw
            ? soilStatusRaw.toLowerCase().includes("dry")
              ? "Dry"
              : "Wet"
            : Number(sensors.soil_moisture_percent ?? 50) < 45
              ? "Dry"
              : "Wet";
      const soilMoisturePct =
        soilRawClamped !== null
          ? Math.round((1 - soilRawClamped / 4095) * 10000) / 100
          : Number(sensors.soil_moisture_percent ?? (soilStatus === "Dry" ? 20 : 75));
      const rainStatus = String(sensors.rain_status || "No Rain");
      const rainStr = rainStatus.toLowerCase();
      const gasStatus = String(sensors.gas_status || "Clean Air");
      const gasStr = gasStatus.toLowerCase();
      const lightStatus = String(sensors.light_status || "Bright");
      const lightStr = lightStatus.toLowerCase();
      const lux = lightStr.includes("bright") ? 6500 : lightStr.includes("dim") || lightStr.includes("mod") ? 2200 : 300;
      live_telemetry[zid] = {
        soil_status: soilStatus,
        ...(soilRawClamped !== null ? { soil_moisture_raw: Math.round(soilRawClamped) } : {}),
        rain_status: rainStatus,
        gas_status: gasStatus,
        light_status: lightStatus,
        soil_moisture: soilMoisturePct,
        temperature: Number(sensors.temperature_c ?? 0),
        air_humidity: Number(sensors.humidity_percent ?? 0),
        luminosity: Number(live.luminosity ?? lux),
        water_tank_level: Number(live.water_tank_level ?? 80),
        co_level: Number(live.co_level ?? (gasStr.includes("clean") ? 16 : 180)),
        rain: !rainStr.includes("no") && rainStr.includes("rain"),
        last_updated: luSec,
      };
    }

    const espActs = live.actuators;
    const espModes = zdoc.actuator_modes && typeof zdoc.actuator_modes === "object" ? zdoc.actuator_modes : {};
    const isAutoMode = (key: string) => String(espModes[key] ?? "AUTO").toUpperCase() !== "MANUAL";
    if (espActs && typeof espActs === "object") {
      const ledAuto = isAutoMode("light");
      actuators[zid] = {
        pump: {
          state: String(espActs.pump || "OFF").toUpperCase() === "ON",
          auto_cutoff_sec: 30,
          started_at: null,
          is_auto: isAutoMode("pump"),
        },
        ventilation: {
          state: String(espActs.fan || "OFF").toUpperCase() === "ON",
          is_auto: isAutoMode("fan"),
        },
        led_lights: {
          state: String(espActs.light || "OFF").toUpperCase() === "ON",
          mode: ledAuto ? "AUTO_16H" : "MANUAL",
          is_auto: ledAuto,
        },
        roof_hatch: {
          state: String(espActs.rain_shelter || "Closed").trim().toLowerCase().startsWith("open"),
          is_auto: isAutoMode("rain_shelter"),
        },
      };
    }
  }

  zones.sort((a, b) => a.id.localeCompare(b.id));
  return { zones, live_telemetry, actuators };
}

interface ActuatorModeToggleProps {
  isAuto: boolean;
  disabled?: boolean;
  onChange: (isAuto: boolean) => void;
  label: string;
}

const ActuatorModeToggle: React.FC<ActuatorModeToggleProps> = ({
  isAuto,
  disabled,
  onChange,
  label,
}) => (
  <div
    role="group"
    aria-label={`${label} control mode`}
    className="inline-flex rounded-lg border border-hairline bg-surface p-0.5"
  >
    <button
      type="button"
      disabled={disabled}
      onClick={() => onChange(true)}
      className={cn(
        "rounded-md px-2.5 py-1 text-xs font-medium transition-colors",
        isAuto ? "bg-accentSoft text-accent" : "text-inkMuted hover:text-ink"
      )}
    >
      Auto
    </button>
    <button
      type="button"
      disabled={disabled}
      onClick={() => onChange(false)}
      className={cn(
        "rounded-md px-2.5 py-1 text-xs font-medium transition-colors",
        !isAuto ? "bg-warningSoft text-warning" : "text-inkMuted hover:text-ink"
      )}
    >
      Manual
    </button>
  </div>
);

export const Supervision: React.FC = () => {
  const queryClient = useQueryClient();
  const [selectedZone, setSelectedZone] = useState("zone_1");
  const [streamSnapshot, setStreamSnapshot] = useState<LiveSnapshot | null>(null);
  const [streamConnected, setStreamConnected] = useState(false);
  const [pumpDuration, setPumpDuration] = useState(30);
  const [actionError, setActionError] = useState<string | null>(null);
  const [updatingKey, setUpdatingKey] = useState<string | null>(null);

  // Agronomist assistant state
  const [chatInput, setChatInput] = useState("");
  const [chatLoading, setChatLoading] = useState(false);
  const [conversationId, setConversationId] = useState<string | undefined>(undefined);
  const [chatHistory, setChatHistory] = useState<
    Array<{ sender: "USER" | "ASSISTANT"; text: string; toolInfo?: string }>
  >([]);

  const { data: initialData, isLoading, error } = useQuery({
    queryKey: ["live-telemetry"],
    queryFn: fetchLiveSnapshotApi,
    refetchInterval: isFirebaseConfigured ? false : 10000,
  });

  // Direct RTDB real-time listener (Firebase mode) OR SSE live stream (Simulator mode)
  useEffect(() => {
    if (isFirebaseConfigured && rtdb) {
      const unsubZones = onValue(ref(rtdb, "greencare/zones"), (snap) => {
        const val = snap.val();
        if (val && typeof val === "object") {
          setStreamConnected(true);
          setStreamSnapshot((prev) => {
            const parsed = parseRtdbZonesSnapshot(val, prev?.zones || initialData?.zones || []);
            return {
              mode: "firebase",
              zones: parsed.zones,
              live_telemetry: parsed.live_telemetry,
              actuators: parsed.actuators,
              active_anomalies: prev?.active_anomalies || initialData?.active_anomalies || {},
            };
          });
        }
      });
      return () => {
        unsubZones();
      };
    }

    const token = localStorage.getItem(DEMO_TOKEN_STORAGE_KEY);
    if (!token) return;
    const es = new EventSource(
      `${API_BASE_URL}/telemetry/stream?token=${encodeURIComponent(token)}`
    );
    es.onopen = () => setStreamConnected(true);
    es.onmessage = (evt) => {
      try {
        const parsed = JSON.parse(evt.data) as LiveSnapshot;
        setStreamSnapshot(parsed);
        setStreamConnected(true);
      } catch {
        // Ignore malformed SSE chunk
      }
    };
    es.onerror = () => setStreamConnected(false);
    return () => es.close();
  }, [initialData]);

  const snapshot = streamSnapshot || initialData;
  const zones = snapshot?.zones || [];
  const reading = snapshot?.live_telemetry?.[selectedZone];
  const actuators = snapshot?.actuators?.[selectedZone];
  const activeZoneMeta = zones.find((z) => z.id === selectedZone);
  const unacknowledgedAlerts = Object.entries(snapshot?.active_anomalies || {}).filter(
    ([, a]) => !a.acknowledged
  );

  const handleToggleActuator = async (
    actuator: "pump" | "roof_hatch" | "ventilation" | "led_lights",
    nextState: boolean,
    extra?: { is_auto?: boolean; auto_cutoff_sec?: number; mode?: "AUTO_16H" | "AUTO_14H" | "MANUAL" }
  ) => {
    setActionError(null);
    setUpdatingKey(`${selectedZone}:${actuator}`);
    try {
      await updateActuatorApi(selectedZone, actuator, {
        state: nextState,
        is_auto: extra?.is_auto ?? false,
        ...extra,
      });
      if (!isFirebaseConfigured || !rtdb) {
        await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      }
    } catch (err) {
      setActionError(getApiErrorMessage(err));
    } finally {
      setUpdatingKey(null);
    }
  };

  const handleSetActuatorMode = async (
    actuator: "pump" | "roof_hatch" | "ventilation" | "led_lights",
    isAuto: boolean
  ) => {
    setActionError(null);
    setUpdatingKey(`${selectedZone}:${actuator}`);
    try {
      await updateActuatorApi(selectedZone, actuator, {
        is_auto: isAuto,
        ...(actuator === "led_lights"
          ? { mode: isAuto ? "AUTO_16H" : "MANUAL" }
          : {}),
      });
      if (!isFirebaseConfigured || !rtdb) {
        await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      }
    } catch (err) {
      setActionError(getApiErrorMessage(err));
    } finally {
      setUpdatingKey(null);
    }
  };

  const handleSendChat = async (promptText?: string) => {
    const text = (promptText ?? chatInput).trim();
    if (!text || chatLoading) return;
    setChatInput("");
    setChatHistory((prev) => [...prev, { sender: "USER", text }]);
    setChatLoading(true);
    try {
      const res: ChatResponse = await sendAssistantChatApi({
        message: text,
        zone_id: selectedZone,
        conversation_id: conversationId,
      });
      setConversationId(res.conversation_id);
      const executedTools = res.tool_calls
        .filter((t) => t.executed)
        .map((t) => `${t.tool || "actuator"}(${t.zone_id || selectedZone})`)
        .join(", ");
      setChatHistory((prev) => [
        ...prev,
        {
          sender: "ASSISTANT",
          text: res.reply,
          toolInfo: executedTools ? `Executed: ${executedTools}` : undefined,
        },
      ]);
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
    } catch (err) {
      setChatHistory((prev) => [
        ...prev,
        { sender: "ASSISTANT", text: `Error: ${getApiErrorMessage(err)}` },
      ]);
    } finally {
      setChatLoading(false);
    }
  };

  if (isLoading && !snapshot) {
    return (
      <div className="space-y-4">
        <div className="h-10 w-64 animate-pulse rounded-lg bg-surfaceMuted" />
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {[1, 2, 3, 4].map((i) => (
            <div key={i} className="h-44 animate-pulse rounded-xl bg-surfaceMuted" />
          ))}
        </div>
      </div>
    );
  }

  if (error && !snapshot) {
    return (
      <Card>
        <CardContent className="p-6 text-sm text-critical">
          Failed to connect to GreenCare telemetry backend: {getApiErrorMessage(error)}
        </CardContent>
      </Card>
    );
  }

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-ink">
            Live Telemetry & Control
          </h1>
          <p className="text-sm text-inkMuted">
            Live greenhouse sensor readings and actuator controls.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Badge variant={streamConnected ? "default" : "warning"}>
            <span className="h-2 w-2 rounded-full bg-current animate-pulse" />
            {streamConnected ? "RTDB Stream Active" : "Reconnecting..."}
          </Badge>
          {unacknowledgedAlerts.length > 0 && (
            <Badge variant="critical">
              <AlertTriangle className="h-3.5 w-3.5" />
              {unacknowledgedAlerts.length} Active Anomalies
            </Badge>
          )}
        </div>
      </div>

      {/* Zone Switcher Tabs */}
      <div className="flex flex-wrap gap-2">
        {zones.map((z) => {
          const active = z.id === selectedZone;
          return (
            <button
              key={z.id}
              type="button"
              onClick={() => setSelectedZone(z.id)}
              className={cn(
                "flex items-center gap-2.5 rounded-xl border px-4 py-2.5 text-left transition-colors",
                active
                  ? "border-accent bg-accentSoft/70 text-ink"
                  : "border-hairline bg-surface text-inkMuted hover:bg-surfaceMuted"
              )}
            >
              <div>
                <div className="text-sm font-semibold text-ink">{z.name}</div>
                <div className="font-mono text-[11px] text-inkMuted">
                  {z.growth_stage} • {z.plant_count} plants
                </div>
              </div>
            </button>
          );
        })}
      </div>

      {/* Gas Safety Banner if dangerous */}
      {reading &&
        ((reading.gas_status && !reading.gas_status.toLowerCase().includes("clean")) ||
          reading.co_level >= 50) && (
        <div className="flex items-center justify-between rounded-xl border border-critical/40 bg-criticalSoft px-4 py-3 text-sm text-critical">
          <div className="flex items-center gap-2 font-semibold">
            <Flame className="h-5 w-5" />
            Gas / Smoke Alert ({reading.gas_status || `${reading.co_level.toFixed(0)} ppm`}) in{" "}
            {activeZoneMeta?.name || selectedZone}!
          </div>
          <Badge variant="critical">Safety Protocol</Badge>
        </div>
      )}

      {/* Primary Live Gauges */}
      {reading && <LiveGauges reading={reading} />}

      {/* Secondary Environment Strip */}
      {reading && (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-4">
          <div className="flex items-center justify-between rounded-xl border border-hairline bg-surface px-4 py-3">
            <div className="flex items-center gap-2.5">
              <Sun className="h-4 w-4 text-warning" />
              <span className="text-xs font-medium text-inkMuted">Light Status</span>
            </div>
            <Badge
              variant={
                (reading.light_status || "Bright").toLowerCase().includes("bright")
                  ? "default"
                  : "secondary"
              }
            >
              {reading.light_status || "Bright"}
            </Badge>
          </div>
          <div className="flex items-center justify-between rounded-xl border border-hairline bg-surface px-4 py-3">
            <div className="flex items-center gap-2.5">
              <Flame className="h-4 w-4 text-inkMuted" />
              <span className="text-xs font-medium text-inkMuted">Gas Status</span>
            </div>
            <Badge
              variant={
                (reading.gas_status || "Clean Air").toLowerCase().includes("clean")
                  ? "default"
                  : "critical"
              }
            >
              {reading.gas_status || "Clean Air"}
            </Badge>
          </div>
          <div className="flex items-center justify-between rounded-xl border border-hairline bg-surface px-4 py-3">
            <div className="flex items-center gap-2.5">
              <CloudRain className="h-4 w-4 text-water" />
              <span className="text-xs font-medium text-inkMuted">Rain Sensor</span>
            </div>
            <Badge variant={reading.rain ? "water" : "secondary"}>
              {reading.rain_status || (reading.rain ? "Rain" : "No Rain")}
            </Badge>
          </div>
          <div className="flex items-center justify-between rounded-xl border border-hairline bg-surface px-4 py-3">
            <span className="text-xs font-medium text-inkMuted">Last Sync</span>
            <span className="font-mono text-xs text-inkMuted tabular-nums">
              {formatUnixTime(reading.last_updated)}
            </span>
          </div>
        </div>
      )}

      {actionError && (
        <div className="rounded-lg border border-critical/30 bg-criticalSoft px-4 py-2.5 text-sm text-critical">
          {actionError}
        </div>
      )}

      {/* Actuators + AI Agronomist Console */}
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
        <Card className="lg:col-span-7">
          <CardHeader>
            <CardTitle>Zone Actuator Command Bus</CardTitle>
            <CardDescription>
              Direct manual overrides for {activeZoneMeta?.name || selectedZone} ({activeZoneMeta?.species}).
            </CardDescription>
          </CardHeader>
          <CardContent className="space-y-3">
            {/* Water Pump */}
            <div className="flex flex-col gap-3 rounded-xl border border-hairline bg-canvas p-4 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-start gap-3">
                <div className="rounded-lg bg-waterSoft p-2.5 text-water">
                  <Droplet className="h-5 w-5" />
                </div>
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-ink">Irrigation Pump</span>
                    <Badge variant={actuators?.pump.state ? "water" : "secondary"}>
                      {actuators?.pump.state ? "ACTIVE" : "IDLE"}
                    </Badge>
                    <Badge variant={actuators?.pump.is_auto !== false ? "default" : "warning"}>
                      {actuators?.pump.is_auto !== false ? "AUTO" : "MANUAL"}
                    </Badge>
                  </div>
                  <p className="mt-0.5 text-xs text-inkMuted">
                    Safety auto-cutoff stops pump automatically after {pumpDuration}s.
                  </p>
                </div>
              </div>
              <div className="flex flex-wrap items-center gap-3">
                <ActuatorModeToggle
                  label="Irrigation Pump"
                  isAuto={actuators?.pump.is_auto !== false}
                  disabled={updatingKey === `${selectedZone}:pump`}
                  onChange={(auto) => handleSetActuatorMode("pump", auto)}
                />
                <Select
                  value={String(pumpDuration)}
                  onChange={(e) => setPumpDuration(Number(e.target.value))}
                  className="h-9 w-24 font-mono text-xs"
                  aria-label="Pump auto-cutoff duration"
                >
                  <option value="15">15s</option>
                  <option value="30">30s</option>
                  <option value="45">45s</option>
                  <option value="60">60s</option>
                  <option value="90">90s</option>
                </Select>
                <Switch
                  checked={Boolean(actuators?.pump.state)}
                  disabled={updatingKey === `${selectedZone}:pump`}
                  onCheckedChange={(checked) =>
                    handleToggleActuator("pump", checked, {
                      is_auto: false,
                      auto_cutoff_sec: pumpDuration,
                    })
                  }
                  aria-label="Toggle irrigation pump"
                />
              </div>
            </div>

            {/* Roof Hatch */}
            <div className="flex flex-col gap-3 rounded-xl border border-hairline bg-canvas p-4 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-center gap-3">
                <div className="rounded-lg bg-surfaceMuted p-2.5 text-ink">
                  <PanelTopOpen className="h-5 w-5" />
                </div>
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-ink">Roof Hatch</span>
                    <Badge variant={actuators?.roof_hatch.is_auto !== false ? "default" : "warning"}>
                      {actuators?.roof_hatch.is_auto !== false ? "AUTO" : "MANUAL"}
                    </Badge>
                  </div>
                  <div className="text-xs text-inkMuted">
                    {actuators?.roof_hatch.state ? "Open for passive cooling / rain intake" : "Closed"}
                  </div>
                </div>
              </div>
              <div className="flex items-center gap-3">
                <ActuatorModeToggle
                  label="Roof Hatch"
                  isAuto={actuators?.roof_hatch.is_auto !== false}
                  disabled={updatingKey === `${selectedZone}:roof_hatch`}
                  onChange={(auto) => handleSetActuatorMode("roof_hatch", auto)}
                />
                <Switch
                  checked={Boolean(actuators?.roof_hatch.state)}
                  disabled={updatingKey === `${selectedZone}:roof_hatch`}
                  onCheckedChange={(checked) =>
                    handleToggleActuator("roof_hatch", checked, { is_auto: false })
                  }
                  aria-label="Toggle roof hatch"
                />
              </div>
            </div>

            {/* Ventilation */}
            <div className="flex flex-col gap-3 rounded-xl border border-hairline bg-canvas p-4 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-center gap-3">
                <div className="rounded-lg bg-surfaceMuted p-2.5 text-ink">
                  <Fan className="h-5 w-5" />
                </div>
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-ink">Air Ventilation</span>
                    <Badge variant={actuators?.ventilation.is_auto !== false ? "default" : "warning"}>
                      {actuators?.ventilation.is_auto !== false ? "AUTO" : "MANUAL"}
                    </Badge>
                  </div>
                  <div className="text-xs text-inkMuted">
                    {actuators?.ventilation.state ? "Extracting excess heat & humidity" : "Standby"}
                  </div>
                </div>
              </div>
              <div className="flex items-center gap-3">
                <ActuatorModeToggle
                  label="Air Ventilation"
                  isAuto={actuators?.ventilation.is_auto !== false}
                  disabled={updatingKey === `${selectedZone}:ventilation`}
                  onChange={(auto) => handleSetActuatorMode("ventilation", auto)}
                />
                <Switch
                  checked={Boolean(actuators?.ventilation.state)}
                  disabled={updatingKey === `${selectedZone}:ventilation`}
                  onCheckedChange={(checked) =>
                    handleToggleActuator("ventilation", checked, { is_auto: false })
                  }
                  aria-label="Toggle ventilation"
                />
              </div>
            </div>

            {/* LED Grow Lights */}
            <div className="flex flex-col gap-3 rounded-xl border border-hairline bg-canvas p-4 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-center gap-3">
                <div className="rounded-lg bg-warningSoft p-2.5 text-warning">
                  <Lightbulb className="h-5 w-5" />
                </div>
                <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-ink">Supplemental LED Lights</span>
                    <Badge variant={actuators?.led_lights.is_auto !== false ? "default" : "warning"}>
                      {actuators?.led_lights.is_auto !== false ? "AUTO" : "MANUAL"}
                    </Badge>
                  </div>
                  <div className="text-xs text-inkMuted">
                    Photoperiod policy: {actuators?.led_lights.mode || "AUTO_16H"}
                  </div>
                </div>
              </div>
              <div className="flex flex-wrap items-center gap-3">
                <ActuatorModeToggle
                  label="Supplemental LED Lights"
                  isAuto={actuators?.led_lights.is_auto !== false}
                  disabled={updatingKey === `${selectedZone}:led_lights`}
                  onChange={(auto) => handleSetActuatorMode("led_lights", auto)}
                />
                <Select
                  value={actuators?.led_lights.mode || "AUTO_16H"}
                  onChange={(e) => {
                    const mode = e.target.value as "AUTO_16H" | "AUTO_14H" | "MANUAL";
                    handleToggleActuator("led_lights", Boolean(actuators?.led_lights.state), {
                      mode,
                      is_auto: mode !== "MANUAL",
                    });
                  }}
                  className="h-9 w-32 font-mono text-xs"
                  aria-label="LED photoperiod mode"
                >
                  <option value="AUTO_16H">AUTO_16H</option>
                  <option value="AUTO_14H">AUTO_14H</option>
                  <option value="MANUAL">MANUAL</option>
                </Select>
                <Switch
                  checked={Boolean(actuators?.led_lights.state)}
                  disabled={updatingKey === `${selectedZone}:led_lights`}
                  onCheckedChange={(checked) =>
                    handleToggleActuator("led_lights", checked, {
                      is_auto: false,
                      mode: "MANUAL",
                    })
                  }
                  aria-label="Toggle LED lights"
                />
              </div>
            </div>
          </CardContent>
        </Card>

        {/* Agronomist AI Console */}
        <Card className="flex flex-col lg:col-span-5">
          <CardHeader>
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2">
                <Bot className="h-5 w-5 text-accent" />
                <CardTitle>AI Agronomist Console</CardTitle>
              </div>
              <Badge variant="default">Tool Calling</Badge>
            </div>
            <CardDescription>
              Ask about {activeZoneMeta?.name || selectedZone} or instruct the agent to trigger irrigation.
            </CardDescription>
          </CardHeader>
          <CardContent className="flex flex-1 flex-col justify-between space-y-3">
            <div className="flex flex-wrap gap-1.5">
              {[
                "Quel est l'état de la zone ?",
                "Arrose cette zone pendant 25s",
                "Turn on ventilation",
              ].map((chip) => (
                <button
                  key={chip}
                  type="button"
                  onClick={() => handleSendChat(chip)}
                  className="rounded-full border border-hairline bg-canvas px-2.5 py-1 text-xs text-inkMuted transition-colors hover:border-accent hover:text-accent"
                >
                  {chip}
                </button>
              ))}
            </div>

            <div className="h-64 space-y-2.5 overflow-y-auto rounded-xl border border-hairline bg-canvas p-3">
              {chatHistory.length === 0 ? (
                <div className="flex h-full items-center justify-center text-center text-xs text-inkMuted">
                  Messages include live RTDB telemetry for {selectedZone}. Try asking the agronomist to
                  irrigate or inspect moisture!
                </div>
              ) : (
                chatHistory.map((msg, i) => (
                  <div
                    key={i}
                    className={cn(
                      "max-w-[90%] rounded-xl px-3 py-2 text-xs leading-relaxed whitespace-pre-line",
                      msg.sender === "USER"
                        ? "ml-auto bg-accent text-onAccent"
                        : "mr-auto border border-hairline bg-surface text-ink"
                    )}
                  >
                    <div>{msg.text}</div>
                    {msg.toolInfo && (
                      <div className="mt-1.5 inline-block rounded bg-accentSoft px-2 py-0.5 font-mono text-[10px] font-semibold text-accent">
                        {msg.toolInfo}
                      </div>
                    )}
                  </div>
                ))
              )}
            </div>

            <form
              onSubmit={(e) => {
                e.preventDefault();
                handleSendChat();
              }}
              className="flex gap-2"
            >
              <Input
                placeholder={`Ask Agronomist about ${selectedZone}...`}
                value={chatInput}
                onChange={(e) => setChatInput(e.target.value)}
                disabled={chatLoading}
              />
              <Button type="submit" disabled={chatLoading || !chatInput.trim()} aria-label="Send message">
                <Send className="h-4 w-4" />
              </Button>
            </form>
          </CardContent>
        </Card>
      </div>
    </div>
  );
};

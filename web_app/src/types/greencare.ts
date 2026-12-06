export interface PlantStageProfile {
  water_ml_per_plant: number;
  kc: number;
  photoperiod_hours: number;
  optimal_moisture_min: number;
  optimal_moisture_max: number;
  target_moisture_pct: number;
  optimal_temp_min_c: number;
  optimal_temp_max_c: number;
  optimal_humidity_min: number;
  optimal_humidity_max: number;
}

export interface PlantProfile {
  id: string;
  name: string;
  source_model: string;
  source_url?: string;
  guild?: string;
  disease_classes?: string[];
  child: PlantStageProfile;
  adult: PlantStageProfile;
  generated_by?: string;
  updated_at?: number;
}

export interface ZoneMeta {
  id: string;
  name: string;
  location: string;
  species: string;
  species_name?: string;
  growth_stage: "CHILD" | "ADULT";
  plant_count: number;
  created_at: number;
  plant_profile?: PlantProfile;
}

export interface LiveTelemetryReading {
  soil_status?: string;
  soil_moisture_raw?: number;
  rain_status?: string;
  gas_status?: string;
  light_status?: string;
  soil_moisture: number;
  temperature: number;
  air_humidity: number;
  luminosity: number;
  water_tank_level: number;
  co_level: number;
  rain: boolean;
  last_updated: number;
}

export interface ZoneActuators {
  pump: { state: boolean; auto_cutoff_sec: number; started_at?: number | null; is_auto?: boolean };
  roof_hatch: { state: boolean; is_auto?: boolean };
  ventilation: { state: boolean; is_auto?: boolean };
  led_lights: { state: boolean; mode: "AUTO_16H" | "AUTO_14H" | "MANUAL"; is_auto?: boolean };
}

export interface ActiveAnomaly {
  id?: string;
  zone_id: string;
  plant_id: string;
  anomaly_type: string;
  confidence: number;
  timestamp: number;
  acknowledged: boolean;
}

export interface AnomalyLog {
  id: string;
  zone_id: string;
  plant_id: string;
  anomaly_type: string;
  confidence: number;
  timestamp: number;
  user_action_taken: string;
}

export interface LiveSnapshot {
  mode: "firebase" | "local_simulator";
  zones: ZoneMeta[];
  live_telemetry: Record<string, LiveTelemetryReading>;
  actuators: Record<string, ZoneActuators>;
  active_anomalies: Record<string, ActiveAnomaly>;
}

export interface TelemetryHistoryRecord {
  id?: string;
  zone_id: string;
  timestamp: number;
  soil_status?: string;
  soil_moisture_raw?: number;
  rain_status?: string;
  gas_status?: string;
  light_status?: string;
  soil_moisture: number;
  temperature: number;
  air_humidity: number;
  luminosity: number;
  water_tank_level: number;
  co_level: number;
  rain: boolean;
}

export interface GreenCareUser {
  uid: string;
  email: string;
  name: string;
  role: "admin" | "user";
  status: "active" | "suspended";
  created_at?: number;
}

export interface DailyWaterPrediction {
  date: string;
  predicted_ml: number;
  recommended_pump_seconds: number;
  rain_expected_mm: number;
  temp_max_c: number;
  et0_mm: number;
  action: "IRRIGATE" | "SKIP_RAIN" | "MONITOR";
}

export interface WaterPredictionResponse {
  zone_id: string;
  zone_name: string;
  species?: string;
  growth_stage: "CHILD" | "ADULT";
  plant_count: number;
  stage_profile?: PlantStageProfile;
  weather_source: string;
  current_telemetry: LiveTelemetryReading;
  total_5day_ml: number;
  today_recommended_ml: number;
  today_recommended_pump_seconds: number;
  daily_schedule: DailyWaterPrediction[];
  summary: string;
  model_r2: number;
  execution_result?: Record<string, unknown> | null;
}

export interface MlMetricsResponse {
  model_type: string;
  n_samples: number;
  train_size: number;
  test_size: number;
  r2_score: number;
  mae_ml: number;
  rmse_ml: number;
  feature_importances: Record<string, number>;
  trained_at: number;
}

export interface ChatResponse {
  conversation_id: string;
  zone_id: string;
  provider: string;
  reply: string;
  tool_calls: Array<Record<string, unknown>>;
  action_suggested: Record<string, unknown> | null;
}

export type AssistantPhase = "context" | "thinking" | "tool_call" | "responding" | "done";

export interface AssistantActivityStep {
  phase: AssistantPhase;
  label: string;
  detail?: string;
  completed: boolean;
}

export interface AssistantActivity {
  phase: AssistantPhase;
  currentLabel: string;
  thoughtBuffer: string;
  steps: AssistantActivityStep[];
  isStreaming: boolean;
}

export type ChatStreamEvent =
  | { type: "status"; phase: AssistantPhase; label: string; detail?: string }
  | { type: "thought"; delta: string }
  | {
      type: "tool";
      name: string;
      status: "calling" | "done" | "error";
      detail?: string;
      result?: Record<string, unknown>;
    }
  | { type: "token"; delta: string }
  | { type: "suggestions_loading" }
  | {
      type: "done";
      conversation_id: string;
      zone_id: string;
      provider: string;
      reply: string;
      tool_calls: Array<Record<string, unknown>>;
      action_suggested: Record<string, unknown> | null;
      suggestions?: string[];
    };

export interface SavedChatMessage {
  sender: "USER" | "ASSISTANT";
  text: string;
  action_suggested?: Record<string, unknown> | null;
  timestamp: number;
}

export interface SavedConversation {
  id: string;
  user_id: string;
  timestamp: number;
  messages: SavedChatMessage[];
  suggestions?: string[];
}

export type RfidCardStatus = "AUTHORIZED" | "UNRECOGNIZED" | "BLOCKED";

export interface RfidLastScan {
  uid: string;
  name: string;
  status: RfidCardStatus;
  granted: boolean;
  zone_id?: string;
  timestamp: number;
}

export interface RfidCard {
  uid: string;
  name: string;
  status: RfidCardStatus;
  first_seen: number;
  last_seen: number;
}

export interface ZoneLiveData {
  zone_id: string;
  zone_name: string;
  sensors?: {
    temperature_c?: number;
    humidity_percent?: number;
    soil_status?: string;
    rain_status?: string;
    gas_status?: string;
    light_status?: string;
  };
  actuators?: {
    pump?: string;
    fan?: string;
    light?: string;
    rain_shelter?: string;
  };
  last_updated?: number;
}

export interface AccessZone {
  id: string;
  name: string;
  description?: string;
  species?: string;
  plant_count?: number;
  growth_stage?: "CHILD" | "ADULT";
  is_active: boolean;
  created_at: number;
  updated_at: number;
  live?: ZoneLiveData;
}

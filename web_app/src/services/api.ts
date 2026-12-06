import axios from "axios";
import { auth, isFirebaseConfigured } from "@/firebase/config";
import { publicSetting } from "@/lib/runtimeConfig";
import type {
  ActiveAnomaly,
  AnomalyLog,
  ChatResponse,
  GreenCareUser,
  LiveSnapshot,
  MlMetricsResponse,
  PlantProfile,
  TelemetryHistoryRecord,
  WaterPredictionResponse,
} from "@/types/greencare";

export const API_BASE_URL = publicSetting("VITE_API_BASE_URL", import.meta.env.VITE_API_BASE_URL) || "/api/v1";
export const DEMO_TOKEN_STORAGE_KEY = "gc_demo_token";
export const DEMO_USER_STORAGE_KEY = "gc_demo_user";

export const apiClient = axios.create({
  baseURL: API_BASE_URL,
  timeout: 15000,
});

let activeAuthToken: string | null = null;

export function setAuthToken(token: string | null) {
  activeAuthToken = token;
}

apiClient.interceptors.request.use(async (config) => {
  let tokenToUse: string | null = null;

  if (isFirebaseConfigured && auth) {
    if (auth.currentUser) {
      try {
        tokenToUse = await auth.currentUser.getIdToken();
      } catch {
        tokenToUse = activeAuthToken;
      }
    } else {
      tokenToUse = activeAuthToken;
    }
  } else {
    tokenToUse = activeAuthToken || localStorage.getItem(DEMO_TOKEN_STORAGE_KEY);
  }

  if (tokenToUse) {
    config.headers.Authorization = `Bearer ${tokenToUse}`;
  } else {
    delete config.headers.Authorization;
  }
  return config;
});

export function getApiErrorMessage(err: unknown): string {
  if (axios.isAxiosError(err)) {
    const detail = err.response?.data?.detail;
    if (typeof detail === "string") return detail;
    if (Array.isArray(detail) && detail[0]?.msg) return String(detail[0].msg);
    return err.message;
  }
  if (err instanceof Error) return err.message;
  return "Unexpected error";
}

export async function demoLoginApi(email: string, password: string) {
  const { data } = await apiClient.post<{
    access_token: string;
    token_type: string;
    user: GreenCareUser;
  }>("/admin/demo-login", { email, password });
  return data;
}

export async function fetchMeApi() {
  const { data } = await apiClient.get<GreenCareUser>("/admin/me");
  return data;
}

export async function fetchLiveSnapshotApi() {
  const { data } = await apiClient.get<LiveSnapshot>("/telemetry/live");
  return data;
}

export async function updateActuatorApi(
  zoneId: string,
  actuator: "pump" | "roof_hatch" | "ventilation" | "led_lights",
  payload: {
    state?: boolean;
    is_auto?: boolean;
    auto_cutoff_sec?: number;
    mode?: "AUTO_16H" | "AUTO_14H" | "MANUAL";
  }
) {
  const { data } = await apiClient.post(`/telemetry/actuators/${zoneId}/${actuator}`, payload);
  return data;
}

export async function fetchTelemetryHistoryApi(params: {
  zone_id?: string;
  start_date?: string;
  end_date?: string;
  limit?: number;
}) {
  const { data } = await apiClient.get<{ count: number; items: TelemetryHistoryRecord[] }>(
    "/telemetry/history",
    { params }
  );
  return data;
}

export async function exportTelemetryCsvApi(params: {
  zone_id?: string;
  start_date?: string;
  end_date?: string;
  limit?: number;
}) {
  const response = await apiClient.get<Blob>("/telemetry/history/export", {
    params,
    responseType: "blob",
  });
  return response.data;
}

export async function triggerManualArchiveApi() {
  const { data } = await apiClient.post<{ archived_count: number }>("/telemetry/archive-now");
  return data;
}

export async function fetchAnomaliesApi(zoneId?: string) {
  const { data } = await apiClient.get<{
    active_anomalies: ActiveAnomaly[];
    logs: AnomalyLog[];
  }>("/telemetry/anomalies", { params: zoneId ? { zone_id: zoneId } : undefined });
  return data;
}

export async function createAnomalyApi(payload: {
  zone_id: string;
  plant_id: string;
  anomaly_type: string;
  confidence: number;
}) {
  const { data } = await apiClient.post("/telemetry/anomalies", payload);
  return data;
}

export async function acknowledgeAnomalyApi(alertId: string, user_action_taken: string) {
  const { data } = await apiClient.patch(`/telemetry/anomalies/${alertId}/acknowledge`, {
    user_action_taken,
  });
  return data;
}

export async function sendAssistantChatApi(payload: {
  message: string;
  zone_id: string;
  conversation_id?: string;
}) {
  const { data } = await apiClient.post<ChatResponse>("/assistant/chat", payload);
  return data;
}

export async function predictWaterNeedApi(payload: {
  zone_id: string;
  growth_stage?: "CHILD" | "ADULT";
  execute_now?: boolean;
}) {
  const { data } = await apiClient.post<WaterPredictionResponse>("/ml/predict-water-need", payload);
  return data;
}

export async function fetchMlMetricsApi() {
  const { data } = await apiClient.get<MlMetricsResponse>("/ml/metrics");
  return data;
}

export async function fetchPlantProfilesApi() {
  const { data } = await apiClient.get<{
    source_model: string;
    count: number;
    items: PlantProfile[];
  }>("/telemetry/plants");
  return data;
}

export async function regeneratePlantProfilesApi(payload?: {
  use_llm?: boolean;
  plant_type?: string;
}) {
  const { data } = await apiClient.post<{ count: number; items: PlantProfile[] }>(
    "/admin/plants/generate",
    payload ?? {}
  );
  return data;
}

export async function syncZoneToBackendApi(
  zoneId: string,
  payload: {
    name: string;
    description?: string;
    species?: string;
    plant_count?: number;
    growth_stage?: "CHILD" | "ADULT";
    is_active?: boolean;
  }
) {
  const { data } = await apiClient.put(`/admin/zones/${encodeURIComponent(zoneId)}`, {
    name: payload.name,
    description: payload.description ?? "",
    species: payload.species,
    plant_count: payload.plant_count,
    growth_stage: payload.growth_stage,
    is_active: payload.is_active,
  });
  return data;
}

export async function deleteZoneFromBackendApi(zoneId: string) {
  const { data } = await apiClient.delete(`/admin/zones/${encodeURIComponent(zoneId)}`);
  return data;
}

export async function fetchUsersApi() {
  const { data } = await apiClient.get<{ count: number; items: GreenCareUser[] }>("/admin/users");
  return data.items;
}

export async function createUserApi(payload: {
  email: string;
  password: string;
  name: string;
  role: "admin" | "user";
}) {
  const { data } = await apiClient.post<{ user: GreenCareUser }>("/admin/users", payload);
  return data.user;
}

export async function updateUserApi(
  uid: string,
  payload: { role?: "admin" | "user"; status?: "active" | "suspended"; name?: string }
) {
  const { data } = await apiClient.patch<{ user: GreenCareUser }>(`/admin/users/${uid}`, payload);
  return data.user;
}

export async function deleteUserApi(uid: string) {
  const { data } = await apiClient.delete<{ deleted: boolean; uid: string }>(`/admin/users/${uid}`);
  return data;
}

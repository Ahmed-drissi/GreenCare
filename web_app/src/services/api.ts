import axios from "axios";
import { auth, isFirebaseConfigured } from "@/firebase/config";
import { publicSetting } from "@/lib/runtimeConfig";
import type {
  ActiveAnomaly,
  AnomalyLog,
  ChatResponse,
  ChatStreamEvent,
  GreenCareUser,
  LiveSnapshot,
  MlMetricsResponse,
  PlantProfile,
  SavedConversation,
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

export async function getCurrentAuthToken(): Promise<string | null> {
  if (isFirebaseConfigured && auth) {
    if (auth.currentUser) {
      try {
        return await auth.currentUser.getIdToken();
      } catch {
        return activeAuthToken;
      }
    }
    return activeAuthToken;
  }
  return activeAuthToken || localStorage.getItem(DEMO_TOKEN_STORAGE_KEY);
}

apiClient.interceptors.request.use(async (config) => {
  const tokenToUse = await getCurrentAuthToken();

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
  previous_suggestions?: string[];
}) {
  const { data } = await apiClient.post<ChatResponse>("/assistant/chat", payload, {
    timeout: 90000,
  });
  return data;
}

export async function streamAssistantChatApi(
  payload: {
    message: string;
    zone_id: string;
    conversation_id?: string;
    previous_suggestions?: string[];
  },
  onEvent: (event: ChatStreamEvent) => void,
  signal?: AbortSignal
): Promise<void> {
  const token = await getCurrentAuthToken();
  const base = API_BASE_URL.replace(/\/+$/, "");
  const res = await fetch(`${base}/assistant/chat/stream`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json; charset=UTF-8",
      Accept: "text/event-stream",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(payload),
    signal,
  });

  if (!res.ok) {
    let detail = `HTTP ${res.status}`;
    try {
      const text = await res.text();
      if (text) {
        try {
          const parsed = JSON.parse(text);
          detail = parsed?.detail ? String(parsed.detail) : text;
        } catch {
          detail = text;
        }
      }
    } catch {
      // ignore read failure
    }
    throw new Error(detail);
  }

  if (!res.body) {
    throw new Error("Streaming response body is unavailable.");
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder("utf-8");
  let buffer = "";

  const processLine = (rawLine: string) => {
    const line = rawLine.trim();
    if (!line.startsWith("data:")) return;
    const rawData = line.slice(5).trim();
    if (!rawData || rawData === "[DONE]") return;
    try {
      const parsed = JSON.parse(rawData) as ChatStreamEvent;
      if (parsed && typeof parsed === "object" && "type" in parsed) {
        onEvent(parsed);
      }
    } catch {
      // ignore malformed SSE chunk
    }
  };

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    const lines = buffer.split(/\r?\n/);
    buffer = lines.pop() ?? "";
    for (const line of lines) {
      processLine(line);
    }
  }
  buffer += decoder.decode();
  if (buffer.trim()) {
    for (const line of buffer.split(/\r?\n/)) {
      processLine(line);
    }
  }
}

export async function fetchAssistantSuggestionsApi(payload: {
  conversation_id?: string;
  language?: string;
  messages?: Array<{ role: string; content: string }>;
  previous_suggestions?: string[];
}) {
  const { data } = await apiClient.post<{
    conversation_id?: string | null;
    suggestions: string[];
  }>(
    "/assistant/suggestions",
    {
      conversation_id: payload.conversation_id,
      language: payload.language ?? "en",
      messages: payload.messages ?? [],
      previous_suggestions: payload.previous_suggestions ?? [],
    },
    { timeout: 60000 }
  );
  return data;
}

export async function fetchConversationsApi() {
  const { data } = await apiClient.get<{
    count: number;
    items: SavedConversation[];
  }>("/assistant/conversations");
  return data.items;
}

export async function fetchConversationByIdApi(conversationId: string) {
  const { data } = await apiClient.get<SavedConversation>(
    `/assistant/conversations/${encodeURIComponent(conversationId)}`
  );
  return data;
}

export async function deleteConversationApi(conversationId: string) {
  const { data } = await apiClient.delete<{ deleted: boolean; id: string }>(
    `/assistant/conversations/${encodeURIComponent(conversationId)}`
  );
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

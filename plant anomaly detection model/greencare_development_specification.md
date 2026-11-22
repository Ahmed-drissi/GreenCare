# GreenCare - System Specification & Technical Roadmap

## 1. Project Context & Current State
The **GreenCare** platform is a smart greenhouse monitoring, automation, and agronomic AI system. The repository currently contains two components:
* `/mobile_app`: Flutter mobile application (UI developed for real-time telemetry, chat assistant, and anomaly alerts).
* `/anomaly_model`: Edge Computer Vision model intended to run on a Raspberry Pi for leaf disease detection.

### Scope of this Phase
You are tasked with implementing the remaining two core pillars of the architecture:
1. **`/backend`**: A FastAPI application in Python handling business logic, AI/LLM orchestration, predictive ML models, background jobs, user management, and Firebase admin operations.
2. **`/web_app`**: A React + TypeScript + Vite Web Dashboard designed for Administrators to manage users, inspect historical telemetry curves, run predictions, and export system metrics.

---

## 2. Temporary Telemetry Hardware Simulator
> **CRITICAL REQUIREMENT:** Hardware (ESP32) is not yet connected. The backend **MUST** simulate the physical hardware layer.

You will implement an async background telemetry loop (`telemetry_simulator.py`) using `APScheduler` inside FastAPI:
* Every **5 to 10 seconds**, it generates realistic sinusoidal/stochastic sensor variations:
  * `soil_moisture` (%, e.g., 30–80%)
  * `temperature` (°C, e.g., 18–34°C)
  * `air_humidity` (%, e.g., 40–85%)
  * `luminosity` (Lux, e.g., 200–12000 Lux)
  * `water_tank_level` (%, e.g., 10–100%)
  * `co_level` (ppm, e.g., 10–600 ppm)
  * `rain` (boolean, `true`/`false`)
* Updates the `/live_telemetry` nodes in **Firebase Realtime Database (RTDB)**.
* Automatically adjusts `soil_moisture` downwards over time (simulating evaporation) and increases `soil_moisture` when an actuator relay state (pump) is marked `active` in RTDB.

---

## 3. Dual-Database Architecture Design

### A. Firebase Realtime Database (RTDB) - Hot State & Command Bus
Used for low-latency live streaming to Flutter and the Web Dashboard.

```json
{
  "live_telemetry": {
    "zone_1": {
      "soil_moisture": 45.2,
      "temperature": 24.8,
      "air_humidity": 62.0,
      "luminosity": 4500,
      "water_tank_level": 82.5,
      "co_level": 15.0,
      "rain": false,
      "last_updated": 1795370400
    }
  },
  "actuators": {
    "zone_1": {
      "pump": { "state": false, "auto_cutoff_sec": 30 },
      "roof_hatch": { "state": false },
      "ventilation": { "state": true },
      "led_lights": { "state": false, "mode": "AUTO_16H" }
    }
  },
  "alerts": {
    "active_anomalies": {
      "alert_101": {
        "zone_id": "zone_1",
        "plant_id": "plant_04",
        "anomaly_type": "Mildiou",
        "confidence": 0.94,
        "timestamp": 1795370400,
        "acknowledged": false
      }
    }
  }
}
```

### B. Cloud Firestore - Cold Storage, History & Relational Metadata
Used for long-term historical records, analytics, and authentication roles.

* **`users/{userId}`**: `{ uid, email, name, role: "admin" | "user", status: "active" | "suspended", created_at }`
* **`zones/{zoneId}`**: `{ name, location, plant_count, created_at }`
* **`plants/{plantId}`**: `{ zone_id, name, species, growth_stage: "CHILD" | "ADULT", planted_at }`
* **`telemetry_history/{docId}`**: `{ zone_id, timestamp, soil_moisture, temperature, air_humidity, luminosity, water_tank_level, co_level, rain }` (Aggregated every 15 minutes by backend background worker).
* **`anomaly_logs/{logId}`**: `{ zone_id, plant_id, anomaly_type, confidence, timestamp, user_action_taken }`
* **`chat_conversations/{convId}`**: `{ user_id, timestamp, messages: [ { sender: "USER" | "ASSISTANT", text, action_suggested, timestamp } ] }`

---

## 4. Backend (`/backend`) Specifications

### Framework & Dependencies
* Python 3.11+
* `fastapi`, `uvicorn`, `pydantic`
* `firebase-admin` (Firebase Authentication verification, RTDB, Firestore, FCM Push)
* `apscheduler` (Cron jobs for simulation, telemetry archiving, photoperiod calculation)
* `google-genai` or `openai` (LLM Agronomist integration with tool calling)
* `scikit-learn` / `lightgbm` (Water prediction model)
* `httpx` (External Weather API integration)

### Core Tasks & Modules

1. **Authentication & RBAC Middleware:**
   * Intercept incoming JWT tokens from headers (`Authorization: Bearer <token>`).
   * Verify token via `firebase_admin.auth.verify_id_token()`.
   * Enforce `admin` role for administrative endpoints.

2. **Agronomist LLM Agent (`/api/v1/assistant/chat`):**
   * Context Injection: When user chats, fetch live RTDB sensor values for their zone.
   * Tool Calling Execution: Enable the LLM to call `trigger_irrigation(zone_id, duration_seconds)`. When called, the backend flips the pump relay state in RTDB to `true` and logs the action in Firestore.

3. **Predictive Water-Need Engine (`/api/v1/ml/predict-water-need`):**
   * Fetch 5-day weather forecasts via external Weather API.
   * Combine forecast with current RTDB soil moisture and temperature.
   * Return predicted irrigation requirements (mL/day) and schedule execution.

4. **Telemetry Archiver Job:**
   * Periodic background task running every 15 minutes to sample `/live_telemetry` in RTDB and write flat documents to Firestore `telemetry_history`.

5. **User Management API (Admin only):**
   * `GET /api/v1/admin/users`: List users.
   * `POST /api/v1/admin/users`: Create new user using Firebase Admin SDK.
   * `PATCH /api/v1/admin/users/{uid}`: Suspend/reactivate account or change role.
   * `DELETE /api/v1/admin/users/{uid}`: Delete account.

---

## 5. Web Admin Dashboard (`/web_app`) Specifications

### Tech Stack
* React 19 + TypeScript + Vite
* Tailwind CSS + shadcn/ui components
* Firebase JS SDK (v10+)
* Recharts (Time-series telemetry visualization)
* Lucide React (Icons)
* Axios / TanStack Query (Backend API calls)

### Pages & Core Features

1. **Authentication Guard:**
   * Login view using Firebase Auth.
   * Verify whether the authenticated user has an `admin` claim/role before granting access.

2. **Live Telemetry & Control Panel (User Story 10):**
   * Displays direct RTDB real-time listeners for all greenhouse zones (Gauges for Temperature, Humidity, Soil Moisture, Tank level).
   * Manual actuator toggle buttons (Pump, Roof Hatch, Vents, LEDs) with immediate RTDB writes.

3. **Historical Supervision & Export (User Stories 10, 11, 12):**
   * Interactive Recharts multi-axis line graphs pulling from Firestore `telemetry_history`.
   * Filters: Select zone, select sensor type, and date range picker.
   * **CSV Export**: Button to flatten and download selected filtered telemetry data as `.csv`.

4. **User Management Dashboard (User Story 9):**
   * Data table rendering users from Firestore `/users`.
   * Action dialogs: Add User, Change Role (`user` $\leftrightarrow$ `admin`), Suspend User, Delete User.

5. **ML Model & Anomaly Metrics (User Stories 27, 28):**
   * View live disease alerts logged from the edge model.
   * Predictive tool UI to trigger water lifecycle estimations manually and inspect accuracy metrics.

---

## 6. Directory Structure to Implement

```text
greencare/
├── mobile_app/                  # Existing Flutter Application
├── anomaly_model/               # Existing Pi CV Anomaly Detection Model
├── backend/                     # FASTAPI BACKEND (TO BUILD)
│   ├── app/
│   │   ├── api/
│   │   │   ├── v1/
│   │   │   │   ├── admin.py
│   │   │   │   ├── assistant.py
│   │   │   │   ├── ml.py
│   │   │   │   └── telemetry.py
│   │   ├── core/
│   │   │   ├── config.py
│   │   │   ├── firebase.py
│   │   │   └── security.py
│   │   ├── services/
│   │   │   ├── llm_agent.py
│   │   │   ├── ml_predictor.py
│   │   │   └── weather_service.py
│   │   ├── tasks/
│   │   │   ├── archiver.py
│   │   │   └── telemetry_simulator.py # Hardware simulation loop
│   │   └── main.py
│   ├── requirements.txt
│   └── .env.example
└── web_app/                     # REACT WEB ADMIN APP (TO BUILD)
    ├── src/
    │   ├── components/
    │   │   ├── ui/              # shadcn UI components
    │   │   ├── DashboardLayout.tsx
    │   │   ├── TelemetryChart.tsx
    │   │   └── LiveGauges.tsx
    │   ├── firebase/
    │   │   └── config.ts
    │   ├── pages/
    │   │   ├── Login.tsx
    │   │   ├── Supervision.tsx
    │   │   ├── History.tsx
    │   │   ├── UserManagement.tsx
    │   │   └── Predictions.tsx
    │   ├── services/
    │   │   └── api.ts
    │   ├── App.tsx
    │   └── main.tsx
    ├── package.json
    ├── tailwind.config.js
    └── vite.config.ts
```

---

## 7. Execution Blueprint & Action Plan

1. **Setup Backend Foundation:**
   * Initialize Python virtual environment in `/backend`.
   * Configure Firebase Admin SDK service account authentication.
   * Start `telemetry_simulator.py` to begin populating Firebase RTDB with synthetic sensor data.

2. **Develop FastAPI Endpoints & LLM Tools:**
   * Build Auth middleware to validate Firebase tokens.
   * Implement LLM Agronomist chat service with function calling for RTDB actuators.
   * Build User CRUD REST endpoints using Firebase Admin SDK.

3. **Build React Web Admin Application:**
   * Initialize Vite React TypeScript project in `/web_app`.
   * Configure Tailwind CSS and shadcn/ui.
   * Connect Firebase Web JS SDK to listen to `/live_telemetry` RTDB node.
   * Implement historical telemetry charting with Recharts and CSV export function.
   * Wire up User Management CRUD views to FastAPI Admin routes.

4. **Testing & Integration:**
   * Verify that Flutter app consumes real-time mock telemetry pushed to RTDB by FastAPI.
   * Test triggering pump relay via LLM chat, confirming state updates in RTDB.
   * Verify Admin Web App correctly displays historical data from Firestore.
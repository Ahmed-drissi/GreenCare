# GreenCare — Smart Greenhouse Platform

GreenCare is an end-to-end smart greenhouse monitoring, automation, and plant health diagnostic platform. It combines a **FastAPI** backend (telemetry simulation, ML water prediction, and AI agronomist), a **Flutter** mobile/web app (operator dashboard, actuator controls, voice-enabled AI assistant, and on-device TFLite leaf anomaly detection), and a **React + Vite** web admin portal (supervision, history, predictions, and user management).

---

## Repository Structure

```text
.
├── backend/                          # FastAPI backend, APScheduler, ML predictor & LLM agent
├── greencare_app/                    # Flutter mobile & web app (FR/EN, on-device TFLite)
├── web_app/                          # React + TypeScript + Vite admin supervision dashboard
├── plant anomaly detection model/    # YOLO training notebook & exported TFLite/NCNN/CoreML models
├── firebase.json                     # Firebase Realtime Database configuration
├── database.rules.json               # Firebase RTDB security rules
└── greencare_zone_1_telemetry.csv    # Sample zone telemetry dataset
```

---

## Key Features

- **Live Telemetry & Microclimate**: Tracks air temperature, humidity, luminosity, soil moisture per zone/pot, water tank level, rain, and CO/smoke safety sensors.
- **Actuator Control & Safety**: Manual and automated irrigation/lighting/ventilation controls with safety interlocks and countdowns.
- **AI Agronomist Assistant**: Supports local LLM inference via **LM Studio** (`google/gemma-4-e4b` on `http://localhost:1234/v1`) or **Google Gemini** (`GEMINI_API_KEY`), with automatic fallback, dynamic follow-up suggestions, and treatment plan generation.
- **ML Water Predictor**: `scikit-learn` water-need forecasting exposed via `/api/v1/ml/...`.
- **On-Device Plant Anomaly Detection**: Bundled INT8 TFLite model (`plant_detector_int8.tflite`) running locally on mobile and web (via LiteRT WASM) for 29-class leaf disease detection.
- **Web Admin Supervision**: Role-based access control, live gauges, telemetry charts, historical logs, ML predictions, and user management.

---

## Prerequisites

- **Python** 3.11+ and [`uv`](https://docs.astral.sh/uv/) (or `pip`)
- **Node.js** 20+ and `npm`
- **Flutter SDK** 3.x+ (with Android SDK / Chrome / iOS toolchain as needed)
- *(Optional)* **LM Studio** running locally on port `1234` for local LLM chat, or a **Gemini API key**
- *(Optional)* **Firebase** project credentials (`DEMO_MODE=true` works out of the box with a local JSON store)

---

## Quick Start

### 1. Backend (FastAPI)

```bash
cd backend
cp .env.example .env   # Optional: defaults work in DEMO_MODE=true
uv venv
```

Activate the virtual environment:

- **Windows (PowerShell):**
  ```powershell
  .\.venv\Scripts\Activate.ps1
  ```
- **macOS / Linux:**
  ```bash
  source .venv/bin/activate
  ```

Install dependencies and start the server:

```bash
uv pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

- API docs: `http://127.0.0.1:8000/docs`
- Health check: `http://127.0.0.1:8000/health`

Run backend tests:

```bash
pytest
```

### 2. Web Admin Dashboard (`web_app`)

```bash
cd web_app
cp .env.example .env   # Optional in demo mode (proxies /api/v1 to localhost:8000)
npm install
npm run dev
```

- Open `http://localhost:5173/`

### 3. Flutter App (`greencare_app`)

```bash
cd greencare_app
flutter pub get
```

Run on **Chrome / Web** (local backend):

```bash
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

Run on a **physical Android/iOS device** (replace `<YOUR_PC_LAN_IP>` with your computer's local IPv4 address on the same Wi-Fi):

```bash
flutter run --dart-define=API_BASE_URL=http://<YOUR_PC_LAN_IP>:8000/api/v1
```

Run Flutter unit & widget tests:

```bash
flutter test
```

---

## Environment & Secrets

- Never commit `.env` files, `serviceAccountKey.json`, or `*firebase-adminsdk*.json` credentials. These are excluded in `.gitignore`.
- By default (`DEMO_MODE=true`), the backend runs with a local telemetry simulator and `data/local_store.json` so you can test the full stack without external cloud keys.

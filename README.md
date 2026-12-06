# GreenCare

GreenCare is a smart greenhouse platform for monitoring growing conditions, controlling greenhouse equipment, and planning irrigation. It combines a Flutter grower app, a React administration dashboard, and a FastAPI backend that can run locally with simulated greenhouse data or use Firebase for authentication and storage.

- **Grower app** monitors greenhouse conditions, controls equipment, flags plant disease from leaf images, and provides an agronomy assistant.
- **Administration dashboard** supervises multiple zones, manages users and actuators, exports telemetry history as CSV, and displays five-day irrigation recommendations.
- **Backend** serves the clients, simulates greenhouse telemetry and ESP32-style automation rules, and archives readings for historical analysis.

## Architecture diagram

```mermaid
flowchart LR
    accTitle: GreenCare system architecture
    accDescr: Flutter and React connect to FastAPI, which handles authentication, telemetry, irrigation, and agronomy services.

    Clients["Flutter grower app<br/>React admin dashboard"]

    subgraph Backend["Backend services"]
        API["FastAPI<br/>/api/v1 · port 8000"]
        Auth["Token verification<br/>and role checks"]
        Telemetry["Telemetry and actuator control<br/>Simulation · archiving"]
        Assistant["Agronomy assistant<br/>and actuator tools"]
        Predictor["Irrigation predictor"]

        API --> Auth
        API --> Telemetry
        API --> Assistant
        API --> Predictor
    end

    subgraph Firebase["Firebase services"]
        Identity["Firebase Authentication"]
        Data["Realtime Database<br/>Cloud Firestore"]
    end

    Clients <-->|"REST and SSE"| API
    Auth -->|"Verifies Firebase ID tokens"| Identity
    Telemetry <-->|"Firebase mode"| Data
    Telemetry <-->|"Demo live state"| Local["Local JSON datastore"]
    Telemetry <-->|"Archived telemetry"| Postgres["PostgreSQL"]
    Assistant <-->|"Prompts and replies"| LLM["LM Studio or Google Gemini"]
    Predictor <-->|"Five-day forecast"| Weather["Open-Meteo or OpenWeatherMap"]
```

### How the components communicate

| Flow | What happens |
| --- | --- |
| **Sign-in and authorization** | In Firebase mode, each client signs in with Firebase and sends its ID token to FastAPI. In demo mode, FastAPI verifies the local account and issues the bearer token. FastAPI checks user roles for administrative routes. |
| **Live telemetry and alerts** | The scheduled simulator generates readings and evaluates ESP32-style rules against the active datastore. Flutter polls FastAPI for updates. The React dashboard loads a snapshot through FastAPI, then subscribes to live telemetry and actuator changes in Realtime Database in Firebase mode or receives server-sent events (SSE) from FastAPI in demo mode. |
| **Actuator control** | The clients send control requests to FastAPI. The API updates desired equipment state in Realtime Database or the local datastore. The simulator reads that state on subsequent ticks, so actions such as turning on a pump affect later readings. |
| **Telemetry history** | The archive job samples live readings every 15 minutes by default. FastAPI writes per-zone snapshots to PostgreSQL and serves history queries and CSV exports. A standalone backend without PostgreSQL uses local JSON history. |
| **Agronomy assistant** | Flutter sends questions to FastAPI. The assistant uses live readings and conversation context, calls the configured model or uses built-in guidance, and streams replies back to Flutter. Supported actions go through backend actuator tools. |
| **Irrigation prediction** | The dashboard requests a prediction from FastAPI. The backend combines the five-day weather forecast with live zone readings and uses its water-need model to return a daily irrigation schedule. A request can also ask the backend to start the recommended irrigation. |
| **Plant diagnosis** | Flutter analyzes leaf images locally with TensorFlow Lite on Android and iOS or LiteRT WebAssembly in the browser. Flutter can send detection labels and confidence scores to FastAPI for a treatment plan and report unhealthy detections as alerts. The leaf image stays in the app. |

The greenhouse control loop shown here uses the backend simulator. The [plant model directory](plant%20anomaly%20detection%20model/) also contains standalone Raspberry Pi and desktop camera scripts for local inference.

## Run with Docker Compose

From the repository root, copy the environment templates. Set your local PostgreSQL password in the root `.env` before starting the stack.

```bash
cp -n .env.example .env
cp -n backend/.env.example backend/.env
cp -n web_app/.env.example web_app/.env
docker compose build
docker compose up -d --no-build --wait
```

Open the [dashboard](http://localhost:5173) and sign in with the demo account configured in `backend/.env`. The [API health endpoint](http://localhost:8000/health) reports `"history_storage": "postgresql"`. To populate an empty history immediately, select **Archive Snapshot Now** on the History page. The named volumes survive container recreation and `docker compose down`. Use `docker compose up -d db` to start PostgreSQL on its own.

| Runtime file | Settings |
| --- | --- |
| [`.env.example`](.env.example) → `.env` | PostgreSQL initialization credentials, dashboard port (`WEB_PORT`), and API port (`API_PORT`). Optional `BACKEND_IMAGE` and `WEB_IMAGE` select image names or tags. |
| [`backend/.env.example`](backend/.env.example) → `backend/.env` | Backend settings such as demo mode, CORS, weather, and the LLM endpoint. Compose connects to `db` by default. Set `HISTORY_DATABASE_URL` to use a different PostgreSQL server. For LM Studio on the Docker host, set `LOCAL_LLM_BASE_URL=http://host.docker.internal:1234/v1` if the server listens on a reachable interface. |
| [`web_app/.env.example`](web_app/.env.example) → `web_app/.env` | Public Firebase settings, the browser-facing `VITE_API_BASE_URL`, and the server-side `BACKEND_UPSTREAM` origin. The defaults proxy same-origin `/api/v1` requests to `http://backend:8000`, so changing the host IP needs no dashboard setting. |

After editing an environment file, run `docker compose up -d --no-build --wait` to apply the changes. PostgreSQL initialization variables apply when the database volume is created. Changing an existing database password also requires updating the PostgreSQL role.

For Firebase mode, mount the service account in the backend using a local `compose.override.yml`:

```yaml
services:
  backend:
    volumes:
      - ./path/to/service-account.json:/run/secrets/firebase.json:ro
```

Set `FIREBASE_CREDENTIALS_PATH=/run/secrets/firebase.json` in `backend/.env` and make the source file readable by the backend container’s UID `10001`. Firebase Authentication, live Realtime Database data, and non-history Firestore records continue to use Firebase.

### Import existing telemetry history

Use one of the commands below to copy previous records into PostgreSQL. The import preserves record IDs and can be rerun without duplicating rows. It leaves the source data intact.

```bash
# Existing Firestore collection, with the service account configured above
docker compose exec backend python -m app.tasks.import_history --firestore

# Existing standalone backend JSON store
docker compose run --rm \
  -v "$PWD/backend/data/local_store.json:/import/local_store.json:ro" \
  backend python -m app.tasks.import_history --json /import/local_store.json
```

## Run without Docker

From the repository root, start the backend and the client you want to use in separate terminals. Set `HISTORY_DATABASE_URL` in `backend/.env` to connect to PostgreSQL. With no PostgreSQL configuration, the standalone demo uses local JSON storage.

### Backend

Install Python and [uv](https://docs.astral.sh/uv/), then run:

```bash
cd backend
cp -n .env.example .env
uv venv
source .venv/bin/activate
uv pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

FastAPI serves [interactive API documentation](http://localhost:8000/docs) and a [health endpoint](http://localhost:8000/health). For demo sign-in, use the email and password set by `DEMO_ADMIN_EMAIL` and `DEMO_ADMIN_PASSWORD` in `backend/.env`.

### React admin dashboard

Install Node.js and npm, then run:

```bash
cd web_app
cp -n .env.example .env
npm ci
npm run dev
```

Open [http://localhost:5173](http://localhost:5173). Vite proxies `/api/v1` to the local backend. Leave the Firebase settings empty for demo sign-in.

### Flutter grower app

Install Flutter with Dart 3.12.2 or newer within the 3.x series. To run the web target against the local demo backend:

```bash
cd greencare_app
flutter pub get
flutter run -d chrome \
  --dart-define=API_BASE_URL=http://localhost:8000/api/v1 \
  --dart-define=FIREBASE_API_KEY=
```

For the Android emulator, use `http://10.0.2.2:8000/api/v1`. For a physical device, use the development machine’s LAN address and keep the device on a network that can reach it. You can also pass these settings from a local file with `--dart-define-from-file=env.json`.

## Configuration

| Area | Settings |
| --- | --- |
| **Firebase backend** | Set `DEMO_MODE=false`, `FIREBASE_DATABASE_URL`, and `FIREBASE_CREDENTIALS_PATH` in `backend/.env`. Use a service account for a Firebase project with email/password Authentication, Realtime Database, and Cloud Firestore enabled. |
| **Firebase clients** | Set the `VITE_FIREBASE_*` fields listed in [`web_app/.env.example`](web_app/.env.example) in the dashboard’s local environment. Pass the project’s `FIREBASE_API_KEY` and backend `API_BASE_URL` to Flutter. The repository contains [Realtime Database rules](database.rules.json). |
| **Agronomy assistant** | Use `LLM_PROVIDER` to select the provider. Configure `LOCAL_LLM_BASE_URL` and `LOCAL_LLM_MODEL` for LM Studio, or `GEMINI_API_KEY` and `GEMINI_MODEL` for Google Gemini. Set `LLM_CONTEXT_WINDOW_TOKENS` to the model’s loaded context length. The backend summarizes older turns as the prompt approaches that budget and keeps the full transcript in chat history. |
| **Weather and scheduling** | Set `GREENHOUSE_LAT` and `GREENHOUSE_LON` for the forecast location. `WEATHER_API_KEY` enables OpenWeatherMap. The backend also supports Open-Meteo and a built-in forecast fallback. Configure the simulator and archive cadence with `TELEMETRY_SIM_INTERVAL_SECONDS` and `ARCHIVER_INTERVAL_MINUTES`. |

## Repository layout

| Path | Contents |
| --- | --- |
| [`backend/`](backend/) | FastAPI routes, authentication, datastore adapters, irrigation prediction, and scheduled jobs |
| [`web_app/`](web_app/) | React and TypeScript administration dashboard |
| [`greencare_app/`](greencare_app/) | Flutter app, on-device diagnostic model, and client tests |
| [`plant anomaly detection model/`](plant%20anomaly%20detection%20model/) | Model training and export assets, plus standalone camera inference scripts |

## Development checks

Run each command from its component directory after installing the dependencies above.

| Component | Command |
| --- | --- |
| Backend | `uv pip install -r requirements-dev.txt`, then `python -m pytest`. Set `TEST_HISTORY_DATABASE_URL` to run the PostgreSQL integration test in a temporary schema. |
| React dashboard | `npm run build` |
| Flutter app | `flutter analyze` and `flutter test` |

# GreenCare — Flutter Mobile Frontend Task Plan

> **Scope:** Frontend UI/UX design & interactive prototype only (mocked telemetry, alerts, AI chat, and vision diagnostic). Backend integration (FastAPI, ESP32/MQTT, push notifications, LLM/Vision APIs) is deferred to a later phase.
> **Target Role:** `Utilisateur (Exploitant / Serre)` — Admin & web supervision features remain on the web platform per the specification.
> **Languages:** French (`fr`) & English (`en`) runtime switcher.

---

## 1. Project Setup & Architecture
- [x] **Initialize Flutter project** (`greencare_app`) in the workspace using clean layered architecture (`lib/domain/`, `lib/data/`, `lib/ui/core/`, `lib/ui/features/`).
- [x] **Configure dependencies** in `pubspec.yaml`:
  - `google_fonts` (`Outfit` for display/UI, `JetBrains Mono` for sensor telemetry & timers)
  - Bundled Phosphor TTF font assets (`assets/fonts/Phosphor.ttf`, `Phosphor-Fill.ttf`) via `lib/ui/core/icons/phosphor_icons.dart` (Dart 3.12 `final class IconData` compatible, zero emojis in UI)
  - `flutter_localizations` & `intl` (FR / EN bilingual support via `l10n.yaml` + ARB files)
  - `go_router` & `provider` (declarative routing and MVVM state management)
  - Custom `CustomPainter` sparklines (`Sparkline`) for compact live sensor trends
- [x] **Define Domain Models** (matching the PDF Class Diagram):
  - `Greenhouse`, `Zone` (`GrowthStage`: `seedling` 16h / `adult` 14h), `Microclimate`, `SafetySensors`, `WaterTank`, `WateringSession`
  - `Actuator` (`pump`, `valve`, `led`, `roof`, `vents`) & `ActuatorStatus` (`active`, `inactive`, `fault`)
  - `GreenhouseAlert` (`info`, `warning`, `critical`)
  - `Conversation` & `ChatMessage` (`user`, `assistant`, `ProposedWatering` action payload)
  - `LeafDiagnostic` (disease, confidence %, treatment steps)

---

## 2. Design System & Theme (`design-taste-frontend` + Flutter)
- [x] **Calibrated Color Palette (Light primary + Dark mode support):**
  - Neutral sage-grey/charcoal surfaces (`#F5F6F3` / `#FFFFFF` in Light; `#0E1110` / `#161A18` charcoal in Dark — no pure `#000000`).
  - Single desaturated botanical Emerald accent (`#1E6F52` / `#4DB38A`), plus semantic status tones (`warning`, `critical`, `water`).
  - No neon outer glows, no purple/blue gradients.
- [x] **Typography Hierarchy:**
  - `Outfit` with tight tracking for headings; `JetBrains Mono` with tabular figures (`tabularFigures`) for all sensor values, countdowns, and percentages.
- [x] **Anti-Card Overuse & Layout:**
  - Left-aligned/asymmetric headers, 1px hairline dividers, and tonal surface shifts instead of wrapping every metric in heavy `Card`s.
  - Responsive `LayoutBuilder` breakpoints for mobile & wide/tablet screens.
- [x] **Mandatory Interactive States & Motion:**
  - Shimmer/skeleton loaders (`Shimmer`, `SkeletonBox` — no generic `CircularProgressIndicator` screens).
  - Designed empty/error states (`EmptyState`, `ErrorState`) and inline form validation (labels **above** inputs).
  - Tactile press scale feedback (`Pressable`) and smooth staggered reveals (`StaggeredReveal`).

---

## 3. Core Mobile Features (Mapped to PDF User Stories)

### A. Authentication & Session (US #8)
- [x] **Login Screen:** Clean asymmetric header, email/username & password fields with labels above inputs, inline validation, password visibility toggle, and language/theme switchers (`FR` / `EN`).
- [x] **Session State:** Mocked sign-in flow transitioning smoothly into the main app shell via `GoRouter` redirect.

### B. Greenhouse Dashboard & Live Telemetry (US #1, #2, #3, #4, #7, #15)
- [x] **Top Status Bar:** Greenhouse summary, **Hardware Status LED** indicator (`Vert` / `Orange` / `Rouge` — US #7), and quick access to Settings/Profile.
- [x] **Microclimate Strip (US #2):** Air temperature, air humidity, and ambient luminosity with live-style tabular readouts + 24h `Sparkline`.
- [x] **Water Tank & Safety Sensors (US #3, #4):**
  - Reservoir water level gauge (`Meter`) with 20% low/critical threshold marker.
  - Rain sensor & CO / smoke detector status pill.
- [x] **Zones & Pots List (US #1, #15, #20, #21):**
  - Per-zone/pot soil moisture breakdown.
  - Plant growth stage badge (`ENFANT` — 16h LED target vs `ADULTE` — 14h LED target) with daily light accumulation progress bar.

### C. Actuators & Manual / Autonomous Control (US #13, #14, #16, #17, #18, #26)
- [x] **"Arroser maintenant" Primary Action (US #13, #14, #16):**
  - Prominent tactile trigger for immediate pump/valve irrigation.
  - Live **Safety Auto-Stop Countdown** (US #16) showing remaining max runtime to prevent root flooding, with manual stop override.
- [x] **Greenhouse Actuator Controls (US #17, #18, #20, #21):**
  - Interactive toggles + AI-auto mode badges for `LED_APPOINT`, `TOIT_OUVRANT`, and `AERATION` (vents), reflecting autonomous rules (rain -> roof, heat/humidity -> vents), plus per-zone growth stage switches.

### D. Alerts & Emergency Flows (US #4, #19, #22, #23 + Sequence Diagram 1)
- [x] **Alerts Center:** Filterable list by severity (`CRITIQUE`, `ATTENTION`, `INFO`) with acknowledge actions.
- [x] **Critical Alert Banners / Modals:**
  - Water leak detected (US #22).
  - Reservoir empty/critical (US #23).
  - **CO / Fire Emergency Simulation (US #19, Seq. Diagram 1):** High-priority persistent banner showing automatic forced emergency sprinkling active + red hardware LED state.

### E. AI Agronomist Assistant & Voice UI (US #29, #30, #31, #32)
- [x] **Conversational Chat Interface (US #29):** Clean message bubbles, quick-prompt chips (e.g., *"Faut-il arroser aujourd'hui ?"*), and contextual greenhouse telemetry summary.
- [x] **Inline Action Proposal Card (US #30):** Assistant proposes a concrete watering action inside the chat with **"Valider et exécuter" / "Confirm & run"** and **"Annuler" / "Cancel"** buttons, updating state on confirmation.
- [x] **Voice Interaction UI (US #31):** Microphone button with animated listening indicator (STT mock) and audio playback control on assistant replies (TTS mock).
- [x] **Conversation History Sheet (US #32):** Browse and reopen past conversations.

### F. Leaf Disease Visual Diagnostic (US #33 + Sequence Diagram 2)
- [x] **Photo Capture / Picker UI:** Camera/gallery upload mock for a suspect leaf, linked to a specific `Zone` / plant.
- [x] **Analysis & Result View (Seq. Diagram 2):**
  - Scanning/skeleton state -> Diagnosis card with custom-painted leaf specimen & confidence %.
  - **AI Agronomist Treatment Plan:** Step-by-step actionable recommendations + climate adjustment trigger + diagnostic history list.

### G. Settings & Preferences
- [x] **Language Switcher:** Instant toggle between **Français** and **English**.
- [x] **Theme Switcher:** Light mode (default) / Dark mode / System.
- [x] **Demo / State Simulator:** Quick sheet to preview Loading, Error, CO Emergency, Leak, Tank Low, and Rain states during frontend review.

---

## 4. Quality & Verification (Frontend)
- [x] Run `flutter analyze` and resolve all lints/warnings.
- [ ] Run `flutter_a11y_agent` audit for contrast, touch targets, and semantic labels.
- [x] Add widget tests for critical flows (Auth inline validation, FR/EN switching, Dashboard telemetry & Control "Arroser maintenant" countdown, AI Chat action confirmation, Alerts acknowledgement).

---

## 5. Deferred (Next Phases — Out of Scope for Now)
- FastAPI REST/WebSocket integration & JWT authentication.
- ESP32 MQTT telemetry stream & real actuator relay commands.
- Firebase Cloud Messaging (FCM) push notifications.
- External Weather API, Predictive Irrigation ML model, and real STT/TTS & Computer Vision inference.

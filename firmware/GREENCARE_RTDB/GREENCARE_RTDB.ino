#include <WiFi.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"

#include <Wire.h>
#include <LiquidCrystal_I2C.h>
#include <SPI.h>
#include <MFRC522.h>
#include <DHT.h>
#include <ESP32Servo.h>

// --- ZONE CONFIGURATION ---
#define ZONE_ID          "zone_1"
#define ZONE_NAME        "Zone 1"

// --- WI-FI & FIREBASE CREDENTIALS ---
#define WIFI_SSID        "WIFI_SSID"
#define WIFI_PASSWORD    "WIFI_PASSWORD"
#define API_KEY          "API_KEY"
#define DATABASE_URL     "DATABASE_URL"

#define USER_EMAIL       "USER_EMAIL"//esp@esp.com
#define USER_PASSWORD    "USER_PASSWORD" //esp32pass

// --- PIN DEFINITIONS ---
#define PIN_DHT          15
#define PIN_SOIL         34
#define PIN_RAIN         35
#define PIN_MQ7          33
#define PIN_LDR          32

#define PIN_SERVO        13
#define PIN_RELAY_PUMP   26   // Relay 1: Pompe à eau
#define PIN_RELAY_FAN    27   // Relay 2: Ventilateur
#define PIN_RELAY_LIGHT  25   // Relay 3: LED

#define PIN_LED_GREEN    12
#define PIN_LED_RED      14

#define RC522_SS_PIN     5
#define RC522_RST_PIN    4

// --- RELAY POLARITY (Active LOW modules) ---
#define RELAY_ACTIVE     LOW
#define RELAY_INACTIVE   HIGH

// --- SENSOR THRESHOLDS ---
#define SOIL_DRY_THRESHOLD   2800
#define TEMP_HIGH_THRESHOLD  30.0
#define HUM_HIGH_THRESHOLD   70.0
#define RAIN_THRESHOLD       2500
#define LDR_DARK_THRESHOLD   3000
#define GAS_ALERT_THRESHOLD  1500

// --- SERVO RAIN SHELTER ---
#define SERVO_RAIN_OPEN      90
#define SERVO_RAIN_CLOSED    0

// --- FIREBASE OBJECTS ---
FirebaseData fbdo;        // Standard read/write object
FirebaseData streamFbdo;  // Dedicated real-time listener for zones/{ZONE_ID}
FirebaseAuth auth;
FirebaseConfig config;
FirebaseJson liveJson;
FirebaseJson actuatorsJson;
FirebaseJson rfidJson;

// --- ACTUATOR MODES (AUTO vs MANUAL) & DESIRED MANUAL STATES ---
volatile bool autoPump        = true;
volatile bool autoFan         = true;
volatile bool autoLight       = true;
volatile bool autoRainShelter = true;

volatile bool manualPumpOn          = false;
volatile bool manualFanOn           = false;
volatile bool manualLightOn         = false;
volatile bool manualRainShelterOpen = false;

// Boot/stream sync guards and RTOS mutex
volatile bool initialSyncReceived = false;
volatile bool forceActuatorSync   = false;
bool streamStarted                = false;
unsigned long lastStreamRetryMs   = 0;
portMUX_TYPE streamMux = portMUX_INITIALIZER_UNLOCKED;

// Last AUTO state pushed to RTDB (-1 = uninitialized / reset on MANUAL)
int lastAutoPumpSent    = -1;
int lastAutoFanSent     = -1;
int lastAutoLightSent   = -1;
int lastAutoShelterSent = -1;

// --- LAST VALID SENSOR READINGS (Prevents 0.0 drops during stream interrupts) ---
float lastValidTemp = NAN;
float lastValidHum  = NAN;

// --- PERIPHERAL INSTANCES ---
LiquidCrystal_I2C lcd(0x27, 16, 2);
MFRC522 rfid(RC522_SS_PIN, RC522_RST_PIN);
#define DHTTYPE DHT22
DHT dht(PIN_DHT, DHTTYPE);
Servo rainServo;

const char* MASTER_UID = "DEADBEEF";

// Non-blocking intervals and timestamps
unsigned long lastSensorRead = 0;
const unsigned long sensorInterval = 2000;

// Relay 3 (LED) 4-second pulse tracker (used only when autoLight == true)
unsigned long ledPulseStartTime = 0;
const unsigned long ledPulseDuration = 4000;
bool isRelay3Active = false;
bool darkTriggerArmed = true;

byte lcdPage = 0;
int currentServoAngle = -1;

bool parseModeStr(String val, bool &outAuto, bool &outManual, bool &hasManual) {
  val.replace("\"", "");
  val.trim();
  val.toUpperCase();
  if (val.length() == 0 || val == "NULL") return false;
  if (val == "AUTO" || val.startsWith("AUTO")) {
    outAuto = true;
    hasManual = false;
    return true;
  }
  if (val == "MANUAL") {
    outAuto = false;
    hasManual = false;
    return true;
  }
  // Fallback for direct command strings written to actuator_modes
  outAuto = false;
  outManual = (val == "ON" || val == "OPEN" || val == "OPENED" || val == "TRUE" || val == "1");
  hasManual = true;
  return true;
}

bool parseStateStr(String val, bool &outState) {
  val.replace("\"", "");
  val.trim();
  val.toUpperCase();
  if (val.length() == 0 || val == "NULL") return false;
  outState = (val == "ON" || val == "OPEN" || val == "OPENED" || val == "TRUE" || val == "1");
  return true;
}

// --- STREAM CALLBACK FOR REAL-TIME APP COMMANDS ---
void streamCallback(FirebaseStream data) {
  String path  = data.dataPath();
  String dtype = data.dataType();

  const char* keys[4] = {"pump", "fan", "light", "rain_shelter"};
  bool hasAuto[4]   = {false, false, false, false};
  bool nextAuto[4]  = {true, true, true, true};
  bool hasState[4]  = {false, false, false, false};
  bool nextState[4] = {false, false, false, false};

  if (dtype == "json") {
    FirebaseJson &json = data.jsonObject();
    FirebaseJsonData result;

    if (path == "/" || path == "/actuator_modes") {
      String modePrefix = (path == "/") ? "actuator_modes/" : "";
      for (int i = 0; i < 4; i++) {
        String key = modePrefix + keys[i];
        if (json.get(result, key.c_str())) {
          bool parsedAuto = true, parsedMan = false, hasMan = false;
          if (parseModeStr(result.stringValue, parsedAuto, parsedMan, hasMan)) {
            hasAuto[i] = true;
            nextAuto[i] = parsedAuto;
            if (hasMan) {
              hasState[i] = true;
              nextState[i] = parsedMan;
            }
          }
        }
      }
    }

    if (path == "/" || path == "/live" || path == "/live/actuators") {
      String actPrefix = (path == "/") ? "live/actuators/" : (path == "/live" ? "actuators/" : "");
      for (int i = 0; i < 4; i++) {
        String key = actPrefix + keys[i];
        if (json.get(result, key.c_str())) {
          bool parsedState = false;
          if (parseStateStr(result.stringValue, parsedState)) {
            hasState[i] = true;
            nextState[i] = parsedState;
          }
        }
      }
    }
  } else if (dtype == "string") {
    String val = data.stringData();
    for (int i = 0; i < 4; i++) {
      if (path == String("/actuator_modes/") + keys[i]) {
        bool parsedAuto = true, parsedMan = false, hasMan = false;
        if (parseModeStr(val, parsedAuto, parsedMan, hasMan)) {
          hasAuto[i] = true;
          nextAuto[i] = parsedAuto;
          if (hasMan) {
            hasState[i] = true;
            nextState[i] = parsedMan;
          }
        }
        break;
      }
      if (path == String("/live/actuators/") + keys[i]) {
        bool parsedState = false;
        if (parseStateStr(val, parsedState)) {
          hasState[i] = true;
          nextState[i] = parsedState;
        }
        break;
      }
    }
  }

  volatile bool* autoPtrs[4]  = {&autoPump, &autoFan, &autoLight, &autoRainShelter};
  volatile bool* statePtrs[4] = {&manualPumpOn, &manualFanOn, &manualLightOn, &manualRainShelterOpen};

  portENTER_CRITICAL(&streamMux);
  bool changed = (path == "/");
  if (path == "/") {
    initialSyncReceived = true;
  }
  for (int i = 0; i < 4; i++) {
    if (hasAuto[i]) {
      initialSyncReceived = true;
      if (*autoPtrs[i] != nextAuto[i]) {
        *autoPtrs[i] = nextAuto[i];
        changed = true;
      }
    }
    if (hasState[i]) {
      if (*statePtrs[i] != nextState[i]) {
        *statePtrs[i] = nextState[i];
        changed = true;
      }
    }
  }
  if (changed) {
    forceActuatorSync = true;
  }
  portEXIT_CRITICAL(&streamMux);
}

void streamTimeoutCallback(bool timeout) {
  if (timeout) {
    Serial.println("[Stream] Timeout, auto-resuming...");
  }
}

void initWiFi() {
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  lcd.clear();
  lcd.setCursor(0, 0);
  lcd.print("Connecting WiFi");

  int dotCol = 0;
  while (WiFi.status() != WL_CONNECTED) {
    delay(400);
    if (dotCol < 16) {
      lcd.setCursor(dotCol++, 1);
      lcd.print(".");
    }
  }
}

void ensureFirebaseStream() {
  if (streamStarted || WiFi.status() != WL_CONNECTED || !Firebase.ready()) {
    return;
  }
  unsigned long nowMs = millis();
  if (lastStreamRetryMs != 0 && (nowMs - lastStreamRetryMs) < 1000) {
    return;
  }
  lastStreamRetryMs = nowMs;

  String zoneStreamPath = "/greencare/zones/" + String(ZONE_ID);
  if (Firebase.RTDB.beginStream(&streamFbdo, zoneStreamPath.c_str())) {
    Firebase.RTDB.setStreamCallback(&streamFbdo, streamCallback, streamTimeoutCallback);
    streamStarted = true;
  } else {
    Serial.print("[Stream] beginStream failed: ");
    Serial.println(streamFbdo.errorReason());
  }
}

void initFirebase() {
  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;

  auth.user.email = USER_EMAIL;
  auth.user.password = USER_PASSWORD;

  config.token_status_callback = tokenStatusCallback;
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);

  ensureFirebaseStream();
}

void setup() {
  Serial.begin(115200);

  pinMode(PIN_RELAY_PUMP, OUTPUT);
  pinMode(PIN_RELAY_FAN, OUTPUT);
  pinMode(PIN_RELAY_LIGHT, OUTPUT);
  pinMode(PIN_LED_GREEN, OUTPUT);
  pinMode(PIN_LED_RED, OUTPUT);

  digitalWrite(PIN_RELAY_PUMP, RELAY_INACTIVE);
  digitalWrite(PIN_RELAY_FAN, RELAY_INACTIVE);
  digitalWrite(PIN_RELAY_LIGHT, RELAY_INACTIVE);
  digitalWrite(PIN_LED_GREEN, LOW);
  digitalWrite(PIN_LED_RED, LOW);

  rainServo.setPeriodHertz(50);
  rainServo.attach(PIN_SERVO, 500, 2400);
  rainServo.write(SERVO_RAIN_CLOSED);
  currentServoAngle = SERVO_RAIN_CLOSED;

  Wire.begin(21, 22);
  lcd.init();
  lcd.backlight();
  lcd.setCursor(0, 0);
  lcd.print("GreenCare Z1...");

  SPI.begin(18, 19, 23, 5);
  rfid.PCD_Init();

  dht.begin();

  initWiFi();
  initFirebase();

  lcd.clear();
  lcd.setCursor(0, 0);
  lcd.print("Zone 1 Ready!");
  delay(1000);
  lcd.clear();
}

void loop() {
  ensureFirebaseStream();
  handleRFID();
  handleRelay3DarknessTimer();

  if (forceActuatorSync || (millis() - lastSensorRead >= sensorInterval)) {
    forceActuatorSync = false;
    lastSensorRead = millis();
    runSensorRoutine();
  }
}

void handleRelay3DarknessTimer() {
  bool curAutoLight;
  bool curManualLight;
  portENTER_CRITICAL(&streamMux);
  curAutoLight   = autoLight;
  curManualLight = manualLightOn;
  portEXIT_CRITICAL(&streamMux);

  // Prioritize user command when Light is in MANUAL mode
  if (!curAutoLight) {
    isRelay3Active = curManualLight;
    digitalWrite(PIN_RELAY_LIGHT, curManualLight ? RELAY_ACTIVE : RELAY_INACTIVE);
    return;
  }

  // Automatic 4-second pulse when Light is in AUTO mode
  int ldrVal = analogRead(PIN_LDR);
  bool isDark = (ldrVal >= LDR_DARK_THRESHOLD);

  if (isDark && darkTriggerArmed) {
    digitalWrite(PIN_RELAY_LIGHT, RELAY_ACTIVE);
    isRelay3Active = true;
    ledPulseStartTime = millis();
    darkTriggerArmed = false;
    forceActuatorSync = true;
  } else if (!isDark) {
    darkTriggerArmed = true;
  }

  if (isRelay3Active && (millis() - ledPulseStartTime >= ledPulseDuration)) {
    digitalWrite(PIN_RELAY_LIGHT, RELAY_INACTIVE);
    isRelay3Active = false;
    forceActuatorSync = true;
  }
}

void handleRFID() {
  if (!rfid.PICC_IsNewCardPresent() || !rfid.PICC_ReadCardSerial()) {
    return;
  }

  char uidStr[16] = "";
  for (byte i = 0; i < rfid.uid.size; i++) {
    char hexByte[3];
    sprintf(hexByte, "%02X", rfid.uid.uidByte[i]);
    strcat(uidStr, hexByte);
  }

  String status = "UNRECOGNIZED";
  String assignedName = "Unknown";
  bool accessGranted = false;

  if (strcmp(uidStr, MASTER_UID) == 0) {
    status = "AUTHORIZED";
    assignedName = "Master";
    accessGranted = true;
  } else if (Firebase.ready() && WiFi.status() == WL_CONNECTED) {
    String cardPath = "/greencare/rfid_cards/" + String(uidStr);

    if (Firebase.RTDB.getJSON(&fbdo, cardPath.c_str()) && fbdo.dataType() != "null") {
      FirebaseJson &cardData = fbdo.jsonObject();
      FirebaseJsonData result;

      if (cardData.get(result, "status")) {
        status = result.stringValue;
        status.replace("\"", "");
        status.trim();
      }
      if (cardData.get(result, "name")) {
        assignedName = result.stringValue;
        assignedName.replace("\"", "");
        assignedName.trim();
      }

      if (status == "AUTHORIZED") {
        accessGranted = true;
      }
      if (assignedName.length() == 0) {
        assignedName = accessGranted ? String(uidStr) : "Unknown";
      }

      Firebase.RTDB.setTimestamp(&fbdo, (cardPath + "/last_seen").c_str());
    } else {
      rfidJson.clear();
      rfidJson.set("uid", uidStr);
      rfidJson.set("name", "");
      rfidJson.set("status", "UNRECOGNIZED");
      rfidJson.set("first_seen/.sv", "timestamp");
      rfidJson.set("last_seen/.sv", "timestamp");
      Firebase.RTDB.setJSON(&fbdo, cardPath.c_str(), &rfidJson);
    }

    rfidJson.clear();
    rfidJson.set("uid", uidStr);
    rfidJson.set("name", assignedName);
    rfidJson.set("status", status);
    rfidJson.set("granted", accessGranted);
    rfidJson.set("timestamp/.sv", "timestamp");
    Firebase.RTDB.setJSON(&fbdo, "/greencare/rfid_last_scan", &rfidJson);
  }

  if (accessGranted) {
    digitalWrite(PIN_LED_GREEN, HIGH);
    lcd.clear();
    lcd.setCursor(0, 0);
    lcd.print("ACCESS GRANTED");
    lcd.setCursor(0, 1);
    lcd.print(assignedName.substring(0, 16));
    delay(1500);
    digitalWrite(PIN_LED_GREEN, LOW);
  } else {
    digitalWrite(PIN_LED_RED, HIGH);
    lcd.clear();
    lcd.setCursor(0, 0);
    lcd.print(status == "BLOCKED" ? "CARD BLOCKED" : "UNRECOGNIZED TAG");
    lcd.setCursor(0, 1);
    lcd.print(uidStr);
    delay(1500);
    digitalWrite(PIN_LED_RED, LOW);
  }

  rfid.PICC_HaltA();
  rfid.PCD_StopCrypto1();
}

void runSensorRoutine() {
  float temp = dht.readTemperature();
  float hum  = dht.readHumidity();
  int soilVal = analogRead(PIN_SOIL);
  int rainVal = analogRead(PIN_RAIN);
  int gasVal  = analogRead(PIN_MQ7);
  int ldrVal  = analogRead(PIN_LDR);

  bool dhtValid = (!isnan(temp) && !isnan(hum) && temp > -40.0 && temp < 80.0);
  if (dhtValid) {
    lastValidTemp = temp;
    lastValidHum  = hum;
  }

  // --- HUMAN-FRIENDLY STATES ---
  bool isSoilDry  = (soilVal > SOIL_DRY_THRESHOLD);
  bool isRaining  = (rainVal < RAIN_THRESHOLD);
  bool isGasAlert = (gasVal >= GAS_ALERT_THRESHOLD);
  bool isDark     = (ldrVal >= LDR_DARK_THRESHOLD);

  // Snapshot actuator modes and manual target states safely
  bool curAutoPump, curAutoFan, curAutoLight, curAutoShelter;
  bool curManualPump, curManualFan, curManualLight, curManualShelter;
  bool curSynced;
  portENTER_CRITICAL(&streamMux);
  curAutoPump      = autoPump;
  curAutoFan       = autoFan;
  curAutoLight     = autoLight;
  curAutoShelter   = autoRainShelter;
  curManualPump    = manualPumpOn;
  curManualFan     = manualFanOn;
  curManualLight   = manualLightOn;
  curManualShelter = manualRainShelterOpen;
  curSynced        = initialSyncReceived;
  portEXIT_CRITICAL(&streamMux);

  // --- 1. SERVO RAIN SHELTER (MANUAL command vs AUTO rain rule) ---
  bool shelterOpen = curAutoShelter ? isRaining : curManualShelter;
  int targetAngle = shelterOpen ? SERVO_RAIN_OPEN : SERVO_RAIN_CLOSED;
  if (currentServoAngle != targetAngle) {
    rainServo.write(targetAngle);
    currentServoAngle = targetAngle;
  }

  // --- 2. RELAY 1: POMPE A EAU (MANUAL command vs AUTO dry+no-rain rule) ---
  bool pumpState = curAutoPump ? (isSoilDry && !isRaining) : curManualPump;
  digitalWrite(PIN_RELAY_PUMP, pumpState ? RELAY_ACTIVE : RELAY_INACTIVE);

  // --- 3. RELAY 2: VENTILATEUR (MANUAL command vs AUTO temp/hum rule) ---
  bool fanState;
  if (!curAutoFan) {
    fanState = curManualFan;
  } else {
    float checkTemp = isnan(lastValidTemp) ? 0.0 : lastValidTemp;
    float checkHum  = isnan(lastValidHum)  ? 0.0 : lastValidHum;
    fanState = (checkTemp > TEMP_HIGH_THRESHOLD || checkHum > HUM_HIGH_THRESHOLD);
  }
  digitalWrite(PIN_RELAY_FAN, fanState ? RELAY_ACTIVE : RELAY_INACTIVE);

  // --- 4. RELAY 3: LIGHT (Ensure manual state stays synchronized) ---
  if (!curAutoLight) {
    isRelay3Active = curManualLight;
    digitalWrite(PIN_RELAY_LIGHT, isRelay3Active ? RELAY_ACTIVE : RELAY_INACTIVE);
  }

  // --- UPLOAD LIVE TELEMETRY (SENSORS ONLY, NEVER CLOBBERING MANUAL ACTUATORS) ---
  if (Firebase.ready() && WiFi.status() == WL_CONNECTED) {
    liveJson.clear();

    liveJson.set("zone_id", ZONE_ID);
    liveJson.set("zone_name", ZONE_NAME);

    // Only update temperature & humidity when a valid reading exists
    if (!isnan(lastValidTemp)) {
      liveJson.set("sensors/temperature_c", lastValidTemp);
    }
    if (!isnan(lastValidHum)) {
      liveJson.set("sensors/humidity_percent", lastValidHum);
    }

    liveJson.set("sensors/soil_moisture_raw", soilVal);
    liveJson.set("sensors/rain_status", isRaining ? "Rain" : "No Rain");
    liveJson.set("sensors/gas_status", isGasAlert ? "Gas Detected" : "Clean Air");
    liveJson.set("sensors/light_status", isDark ? "Dark" : "Bright");
    liveJson.set("last_updated/.sv", "timestamp");

    String liveZonePath = "/greencare/zones/" + String(ZONE_ID) + "/live";
    Firebase.RTDB.updateNode(&fbdo, liveZonePath.c_str(), &liveJson);

    // Reset AUTO tracker whenever an actuator is in MANUAL mode
    if (!curAutoPump)    lastAutoPumpSent = -1;
    if (!curAutoFan)     lastAutoFanSent = -1;
    if (!curAutoLight)   lastAutoLightSent = -1;
    if (!curAutoShelter) lastAutoShelterSent = -1;

    // Only update /live/actuators keys that are in AUTO mode AND changed
    if (curSynced) {
      int nextPumpInt    = pumpState ? 1 : 0;
      int nextFanInt     = fanState ? 1 : 0;
      int nextLightInt   = isRelay3Active ? 1 : 0;
      int nextShelterInt = shelterOpen ? 1 : 0;

      bool sendPump    = curAutoPump    && (lastAutoPumpSent != nextPumpInt);
      bool sendFan     = curAutoFan     && (lastAutoFanSent != nextFanInt);
      bool sendLight   = curAutoLight   && (lastAutoLightSent != nextLightInt);
      bool sendShelter = curAutoShelter && (lastAutoShelterSent != nextShelterInt);

      if (sendPump || sendFan || sendLight || sendShelter) {
        actuatorsJson.clear();
        if (sendPump)    actuatorsJson.set("pump", pumpState ? "ON" : "OFF");
        if (sendFan)     actuatorsJson.set("fan", fanState ? "ON" : "OFF");
        if (sendLight)   actuatorsJson.set("light", isRelay3Active ? "ON" : "OFF");
        if (sendShelter) actuatorsJson.set("rain_shelter", shelterOpen ? "Open" : "Closed");

        String actsPath = "/greencare/zones/" + String(ZONE_ID) + "/live/actuators";
        if (Firebase.RTDB.updateNode(&fbdo, actsPath.c_str(), &actuatorsJson)) {
          if (sendPump)    lastAutoPumpSent = nextPumpInt;
          if (sendFan)     lastAutoFanSent = nextFanInt;
          if (sendLight)   lastAutoLightSent = nextLightInt;
          if (sendShelter) lastAutoShelterSent = nextShelterInt;
        }
      }
    }
  }

  // --- LCD STATUS DISPLAY ---
  float displayTemp = isnan(lastValidTemp) ? 0.0 : lastValidTemp;
  float displayHum  = isnan(lastValidHum)  ? 0.0 : lastValidHum;

  lcd.clear();
  if (lcdPage == 0) {
    lcd.setCursor(0, 0);
    lcd.print("T:"); lcd.print(displayTemp, 1); lcd.print("C H:"); lcd.print(displayHum, 0); lcd.print("%");
    lcd.setCursor(0, 1);
    lcd.print("Pmp:"); lcd.print(pumpState ? "ON " : "OFF ");
    lcd.print("Fan:"); lcd.print(fanState ? "ON" : "OFF");
    lcdPage = 1;
  } else {
    lcd.setCursor(0, 0);
    lcd.print("Soil:"); lcd.print(isSoilDry ? "DRY " : "WET ");
    lcd.print("Gas:"); lcd.print(isGasAlert ? "YES" : "NO");
    lcd.setCursor(0, 1);
    lcd.print("Rain:"); lcd.print(isRaining ? "YES " : "NO  ");
    lcd.print("L3:"); lcd.print(isRelay3Active ? "ON" : "OFF");
    lcdPage = 0;
  }
}
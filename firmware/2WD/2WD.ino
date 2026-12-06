// --- MOTOR DRIVER PINS (L298N) ---
#define ENA 5   // Left motor PWM speed
#define IN1 7   // Left motor forward
#define IN2 6   // Left motor backward

#define IN3 8   // Right motor forward
#define IN4 9   // Right motor backward
#define ENB 10  // Right motor PWM speed

// --- IR LINE SENSOR PINS (PCB routed to A3 & A2) ---
#define IR_LEFT  A3
#define IR_RIGHT A2

// --- SENSOR POLARITY ---
#define ON_BLACK HIGH
#define ON_WHITE LOW

// --- TIMING & SPEEDS ---
const unsigned long MOVE_DURATION_MS = 220;    // ~5 cm step forward
const unsigned long STOP_DURATION_MS = 5000;   // 5-second pause between steps
const unsigned long TURN_180_MS      = 570;    // Exact 180° spin duration
const unsigned long CLEAR_END_MS     = 450;    // Min forward clearance out of white end-zone
const unsigned long CLEAR_MAX_MS     = 800;    // Failsafe max clearance time
const unsigned long END_CONFIRM_MS   = 100;    // Both sensors on white for 100ms = end of line

const int BASE_SPEED = 125;
const int TURN_SPEED = 150;
const int SPIN_SPEED = 185;

// --- LAP & STATE VARIABLES ---
const int MAX_LAPS = 2;
int completedLaps = 0;

bool goingToDestination = true;
bool isMoving           = true;
bool sawBlackLine       = false;
bool clearingTurnZone   = false;
unsigned long stateStartTime = 0;
unsigned long whiteStartTime = 0;

void setup() {
  Serial.begin(9600);

  pinMode(ENA, OUTPUT);
  pinMode(IN1, OUTPUT);
  pinMode(IN2, OUTPUT);
  pinMode(IN3, OUTPUT);
  pinMode(IN4, OUTPUT);
  pinMode(ENB, OUTPUT);

  pinMode(IR_LEFT, INPUT);
  pinMode(IR_RIGHT, INPUT);

  stopMotors();
  delay(2000);

  Serial.println("START_LAP_1");
  stateStartTime = millis();
}

void loop() {
  if (completedLaps >= MAX_LAPS) {
    stopMotors();
    return;
  }

  unsigned long currentMillis = millis();
  int L = digitalRead(IR_LEFT);
  int R = digitalRead(IR_RIGHT);

  // --- POST-TURN LOCK: Drive back onto black line before re-arming end detection ---
  if (clearingTurnZone) {
    if (L == ON_BLACK || R == ON_BLACK) {
      followBlackLine(L, R);
      sawBlackLine = true;
    } else {
      moveForward(BASE_SPEED, BASE_SPEED);
    }

    unsigned long elapsed = currentMillis - stateStartTime;
    if ((elapsed >= CLEAR_END_MS && sawBlackLine) || elapsed >= CLEAR_MAX_MS) {
      clearingTurnZone = false;
      whiteStartTime = 0;
      stateStartTime = currentMillis;
    }
    return;
  }

  if (isMoving) {
    // 1. Check if either sensor sees the black line
    if (L == ON_BLACK || R == ON_BLACK) {
      sawBlackLine = true;
      whiteStartTime = 0;
      followBlackLine(L, R);
    } 
    else {
      // Both sensors see WHITE
      moveForward(BASE_SPEED, BASE_SPEED);

      if (sawBlackLine) {
        if (whiteStartTime == 0) {
          whiteStartTime = currentMillis;
        } 
        else if (currentMillis - whiteStartTime >= END_CONFIRM_MS) {
          handleEndOfLine();
          return;
        }
      }
    }

    // 2. Finish 5 cm step -> pause for 5 seconds
    if (currentMillis - stateStartTime >= MOVE_DURATION_MS) {
      stopMotors();
      isMoving = false;
      whiteStartTime = 0;
      stateStartTime = currentMillis;
    }
  } 
  else {
    stopMotors();
    if (currentMillis - stateStartTime >= STOP_DURATION_MS) {
      isMoving = true;
      stateStartTime = currentMillis;
    }
  }
}

void followBlackLine(int L, int R) {
  if (L == ON_BLACK && R == ON_BLACK) {
    moveForward(BASE_SPEED, BASE_SPEED);
  } 
  else if (L == ON_BLACK && R == ON_WHITE) {
    turnLeft(TURN_SPEED);
  } 
  else if (L == ON_WHITE && R == ON_BLACK) {
    turnRight(TURN_SPEED);
  }
}

void handleEndOfLine() {
  stopMotors();
  delay(400);
  sawBlackLine = false;
  whiteStartTime = 0;

  if (goingToDestination) {
    Serial.println("[ARRIVED DEST] Executing 180 turn...");
    execute180Turn();

    goingToDestination = false;
    clearingTurnZone   = true;
    isMoving           = true;
    stateStartTime     = millis();
  } 
  else {
    completedLaps++;
    if (completedLaps == 1) {
      Serial.println("LAP_1_DONE:STOP_CAPTURE");
      execute180Turn();

      Serial.println("START_LAP_2");
      goingToDestination = true;
      clearingTurnZone   = true;
      isMoving           = true;
      stateStartTime     = millis();
    } 
    else {
      Serial.println("LAP_2_DONE:STOP_CAPTURE");
      Serial.println("DAILY_LIMIT_REACHED");
      stopMotors();
    }
  }
}

void execute180Turn() {
  digitalWrite(IN1, LOW);
  digitalWrite(IN2, HIGH);
  digitalWrite(IN3, HIGH);
  digitalWrite(IN4, LOW);

  analogWrite(ENA, SPIN_SPEED);
  analogWrite(ENB, SPIN_SPEED);

  delay(TURN_180_MS);
  stopMotors();
  delay(300);
}

void moveForward(int leftSpeed, int rightSpeed) {
  digitalWrite(IN1, HIGH);
  digitalWrite(IN2, LOW);
  analogWrite(ENA, constrain(leftSpeed, 0, 255));

  digitalWrite(IN3, HIGH);
  digitalWrite(IN4, LOW);
  analogWrite(ENB, constrain(rightSpeed, 0, 255));
}

void turnLeft(int speed) {
  digitalWrite(IN1, LOW);
  digitalWrite(IN2, LOW);
  analogWrite(ENA, 0);

  digitalWrite(IN3, HIGH);
  digitalWrite(IN4, LOW);
  analogWrite(ENB, constrain(speed, 0, 255));
}

void turnRight(int speed) {
  digitalWrite(IN1, HIGH);
  digitalWrite(IN2, LOW);
  analogWrite(ENA, constrain(speed, 0, 255));

  digitalWrite(IN3, LOW);
  digitalWrite(IN4, LOW);
  analogWrite(ENB, 0);
}

void stopMotors() {
  digitalWrite(IN1, HIGH);
  digitalWrite(IN2, HIGH);
  analogWrite(ENA, 0);

  digitalWrite(IN3, HIGH);
  digitalWrite(IN4, HIGH);
  analogWrite(ENB, 0);
}
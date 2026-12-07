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

// --- TIMING & SPEEDS (Slow & smooth for camera stability) ---
const unsigned long MOVE_DURATION_MS    = 310;    // ~5 cm step at slower speed (avoids shaking)
const unsigned long STOP_DURATION_MS    = 5000;   // 5-second pause for Raspberry Pi capture
const unsigned long TURN_180_MS         = 330;    // Exact 180° spin duration
const unsigned long BOTH_BLACK_MS       = 80;     // Both sensors on black for 80ms = end bar
const unsigned long POST_TURN_LOCK_MS   = 500;    // Ignore end-bar right after a 180° turn

const int BASE_SPEED = 80;                      // Slow, steady forward speed (tune 80-100 if needed)
const int TURN_SPEED = 105;                     // Gentle steering correction
const int SPIN_SPEED = 185;                     // Keep enough torque for clean 180° turns

// --- LAP & STATE VARIABLES ---
const int MAX_LAPS = 2;
int completedLaps = 0;

bool goingToDestination = true;
bool isMoving           = true;
unsigned long stateStartTime    = 0;
unsigned long bothBlackStart    = 0;
unsigned long postTurnLockUntil = 0;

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

  if (isMoving) {
    // 1. Check if BOTH sensors capture BLACK (end-of-track marker)
    if (L == ON_BLACK && R == ON_BLACK) {
      if (currentMillis >= postTurnLockUntil) {
        if (bothBlackStart == 0) {
          bothBlackStart = currentMillis;
        } else if (currentMillis - bothBlackStart >= BOTH_BLACK_MS) {
          bothBlackStart = 0;
          handleEndMarker();
          return;
        }
      }
      moveForward(BASE_SPEED, BASE_SPEED);
    }
    else {
      bothBlackStart = 0;

      // 2. Adjust direction when one sensor touches the narrow black line
      if (L == ON_BLACK && R == ON_WHITE) {
        turnRight(TURN_SPEED);
      }
      else if (L == ON_WHITE && R == ON_BLACK) {
        turnLeft(TURN_SPEED);
      }
      else {
        moveForward(BASE_SPEED, BASE_SPEED);
      }
    }

    // 3. Finish ~5 cm step -> pause for 5 seconds for camera capture
    if (currentMillis - stateStartTime >= MOVE_DURATION_MS) {
      stopMotors();
      isMoving = false;
      bothBlackStart = 0;
      stateStartTime = currentMillis;
    }
  }
  else {
    stopMotors();
    if (currentMillis - stateStartTime >= STOP_DURATION_MS) {
      isMoving = true;
      bothBlackStart = 0;
      stateStartTime = currentMillis;
    }
  }
}

void handleEndMarker() {
  stopMotors();
  delay(300);

  if (goingToDestination) {
    Serial.println("[ARRIVED DEST] Both black detected -> Executing 180 turn...");
    execute180Turn();

    goingToDestination = false;
    isMoving           = true;
    postTurnLockUntil  = millis() + POST_TURN_LOCK_MS;
    stateStartTime     = millis();
  }
  else {
    completedLaps++;
    if (completedLaps == 1) {
      Serial.println("LAP_1_DONE:STOP_CAPTURE");
      execute180Turn();

      Serial.println("START_LAP_2");
      goingToDestination = true;
      isMoving           = true;
      postTurnLockUntil  = millis() + POST_TURN_LOCK_MS;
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
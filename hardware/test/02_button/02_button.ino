// 2단계: 버튼. NO -> P32 S, COM -> P32 G
const int PIN_BUTTON = 32;
const uint32_t DEBOUNCE_MS = 30;

void setup() {
  Serial.begin(115200);
  pinMode(PIN_BUTTON, INPUT_PULLUP);  // 누르면 LOW
  delay(500);
  Serial.println("[02] 버튼을 5번 눌러 주세요.");
  if (digitalRead(PIN_BUTTON) == LOW) {
    Serial.println("[02] 누르지 않았는데 눌림 상태입니다. NC가 아니라 NO에 연결했는지 확인하세요.");
  }
}

void loop() {
  static bool stable = HIGH, last = HIGH;
  static uint32_t changedAt = 0;
  static int presses = 0;

  bool now = digitalRead(PIN_BUTTON);

  static uint32_t reportedAt = 0;
  if (millis() - reportedAt >= 3000) {  // 배선 확인용 현재 값
    reportedAt = millis();
    Serial.printf("[02] 현재 핀 값: %s\n", now == LOW ? "LOW(눌림)" : "HIGH(안 눌림)");
  }
  if (now != last) {
    last = now;
    changedAt = millis();
  }
  if (now != stable && millis() - changedAt >= DEBOUNCE_MS) {
    stable = now;
    if (stable == LOW) {
      Serial.printf("[02] 눌림 %d회\n", ++presses);
      if (presses == 5) Serial.println("[02] 통과");
    } else {
      Serial.println("[02] 뗌");
    }
  }
}

// 3단계: PIR. VCC -> P27 V, OUT -> P27 S, GND -> P27 G
const int PIN_PIR = 27;
const uint32_t WARMUP_S = 60;  // 전원 직후에는 값이 불안정하다

void setup() {
  Serial.begin(115200);
  pinMode(PIN_PIR, INPUT_PULLDOWN);  // 선이 빠지면 항상 LOW
  delay(500);
  for (uint32_t s = WARMUP_S; s > 0; s -= 5) {
    Serial.printf("[03] 예열 중, %lu초 남음\n", (unsigned long)s);
    delay(5000);
  }
  Serial.println("[03] 시작. 가만히 있다가 센서 앞에서 손을 흔드세요.");
}

void loop() {
  static int last = -1;
  static int detections = 0;
  static bool passed = false;
  static bool sawIdle = false;

  int now = digitalRead(PIN_PIR);
  if (now != last) {
    last = now;
    if (now == HIGH) {
      Serial.printf("[03] 움직임 감지 %d회\n", ++detections);
    } else {
      Serial.println("[03] 감지 없음");
      sawIdle = true;
    }
    // 감지와 해제를 여러 번 오가야 통과
    if (!passed && detections >= 3 && sawIdle && now == LOW) {
      passed = true;
      Serial.println("[03] 통과");
    }
  }
  delay(50);
}

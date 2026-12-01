// 버튼(P32), PIR(P27), SHT31(SDA 21, SCL 22) 동시 점검. LED 링과 스피커는 다루지 않는다.
#include <Wire.h>

const int PIN_BUTTON = 32;
const int PIN_PIR = 27;
const int PIN_SDA = 21;
const int PIN_SCL = 22;
const uint32_t PIR_WARMUP_MS = 60000;  // 전원 직후에는 PIR 값이 불안정하다
const int BUTTON_TARGET = 5;
const int PIR_TARGET = 3;
const int SHT_TARGET = 5;

int presses = 0;
int detections = 0;
int shtGood = 0;
uint8_t shtAddress = 0;

uint8_t crc8(const uint8_t *data) {  // SHT3x 규격: 다항식 0x31, 초기값 0xFF
  uint8_t crc = 0xFF;
  for (int i = 0; i < 2; i++) {
    crc ^= data[i];
    for (int b = 0; b < 8; b++) crc = (crc & 0x80) ? (crc << 1) ^ 0x31 : crc << 1;
  }
  return crc;
}

bool findSensor() {
  for (uint8_t a : {0x44, 0x45}) {
    Wire.beginTransmission(a);
    if (Wire.endTransmission() == 0) {
      shtAddress = a;
      return true;
    }
  }
  return false;
}

bool readSensor(float &temperature, float &humidity) {
  Wire.beginTransmission(shtAddress);
  Wire.write(0x24);  // 단발 측정, 높은 정밀도
  Wire.write(0x00);
  if (Wire.endTransmission() != 0) return false;
  delay(20);
  if (Wire.requestFrom(shtAddress, (uint8_t)6) != 6) return false;
  uint8_t d[6];
  for (int i = 0; i < 6; i++) d[i] = Wire.read();
  if (crc8(d) != d[2] || crc8(d + 3) != d[5]) return false;
  temperature = -45.0f + 175.0f * ((d[0] << 8) | d[1]) / 65535.0f;
  humidity = 100.0f * ((d[3] << 8) | d[4]) / 65535.0f;
  return true;
}

void checkButton() {
  static int stable = HIGH;
  static int raw = HIGH;
  static uint32_t changedAt = 0;
  int now = digitalRead(PIN_BUTTON);
  if (now != raw) {
    raw = now;
    changedAt = millis();
  }
  if (raw != stable && millis() - changedAt >= 30) {
    stable = raw;
    if (stable == LOW) Serial.printf("[버튼] 눌림 %d회\n", ++presses);
  }
}

void checkPir() {
  if (millis() < PIR_WARMUP_MS) return;
  static int last = -1;
  int now = digitalRead(PIN_PIR);
  if (now != last) {
    last = now;
    if (now == HIGH) Serial.printf("[PIR] 움직임 감지 %d회\n", ++detections);
    else Serial.println("[PIR] 감지 없음");
  }
}

void checkSht() {
  static uint32_t lastAt = 0;
  if (millis() - lastAt < 2000) return;
  lastAt = millis();
  float t, h;
  if (shtAddress == 0 && !findSensor()) {
    Serial.println("[SHT31] 센서를 못 찾음");
  } else if (readSensor(t, h)) {
    shtGood++;
    Serial.printf("[SHT31] 온도 %.1f C, 습도 %.1f %% (주소 0x%02X)\n", t, h, shtAddress);
  } else {
    Serial.println("[SHT31] 읽기 실패");
    shtAddress = 0;
    shtGood = 0;
  }
}

void report() {
  static uint32_t lastAt = 0;
  if (millis() - lastAt < 5000) return;
  lastAt = millis();
  uint32_t warm = millis() < PIR_WARMUP_MS ? (PIR_WARMUP_MS - millis()) / 1000 : 0;
  Serial.printf("[요약] 버튼 %d/%d (지금 %s), PIR %d/%d (예열 %lu초), SHT31 %d/%d\n",
                presses, BUTTON_TARGET, digitalRead(PIN_BUTTON) == LOW ? "눌림" : "안 눌림",
                detections, PIR_TARGET, (unsigned long)warm, shtGood, SHT_TARGET);
  if (presses >= BUTTON_TARGET && detections >= PIR_TARGET && shtGood >= SHT_TARGET) {
    Serial.println("[전체] 통과");
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  pinMode(PIN_PIR, INPUT_PULLDOWN);  // 선이 빠지면 항상 LOW
  Wire.begin(PIN_SDA, PIN_SCL);
  delay(500);
}

void loop() {
  checkButton();
  checkPir();
  checkSht();
  report();
  delay(5);
}

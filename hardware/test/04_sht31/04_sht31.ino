// 4단계: SHT31. VCC -> 전압 선택 핀의 3.3V, GND -> P21 G, SDA -> P21 S, SCL -> P22 S
#include <Wire.h>

const int PIN_SDA = 21;
const int PIN_SCL = 22;
uint8_t address = 0;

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
      address = a;
      return true;
    }
  }
  return false;
}

bool readSensor(float &temperature, float &humidity) {
  Wire.beginTransmission(address);
  Wire.write(0x24);  // 단발 측정, 높은 정밀도
  Wire.write(0x00);
  if (Wire.endTransmission() != 0) return false;
  delay(20);
  if (Wire.requestFrom(address, (uint8_t)6) != 6) return false;
  uint8_t d[6];
  for (int i = 0; i < 6; i++) d[i] = Wire.read();
  if (crc8(d) != d[2] || crc8(d + 3) != d[5]) return false;
  temperature = -45.0f + 175.0f * ((d[0] << 8) | d[1]) / 65535.0f;
  humidity = 100.0f * ((d[3] << 8) | d[4]) / 65535.0f;
  return true;
}

void setup() {
  Serial.begin(115200);
  delay(500);
  Wire.begin(PIN_SDA, PIN_SCL);
}

void loop() {
  static int good = 0;
  float t, h;
  if (address == 0 && !findSensor()) {
    Serial.println("[04] 센서를 못 찾음. USB를 뽑고 VCC, GND, SDA, SCL과 납땜을 확인하세요.");
  } else if (readSensor(t, h)) {
    Serial.printf("[04] 온도 %.1f C, 습도 %.1f %% (주소 0x%02X)\n", t, h, address);
    if (++good == 5) Serial.println("[04] 통과. 센서에 입김을 불면 습도가 올라가는지도 보세요.");
  } else {
    Serial.println("[04] 읽기 실패");
    address = 0;
    good = 0;
  }
  delay(2000);
}

// LED 링 간이 합선 확인. 링에 전원을 넣지 않는다.
// 링 5V 선 -> P32 노랑(S), 링 GND 선 -> GND 핀 묶음, DI 선은 연결하지 않는다.
// ESP32 내부 풀업(약 45k옴, 3.3V)으로 아주 약한 전류만 흘리고 P32 전압을 읽는다.
// 완전히 붙은 합선을 찾는 보조 확인이며 멀티미터를 대신하지 않는다.
#include "driver/rtc_io.h"

const int PIN_PROBE = 32;
const uint32_t SHORT_MV = 150;  // 이보다 낮으면 합선으로 본다

void setup() {
  Serial.begin(115200);
  analogReadMilliVolts(PIN_PROBE);  // 핀을 아날로그 입력으로 설정
  rtc_gpio_pullup_en((gpio_num_t)PIN_PROBE);
  delay(500);
}

void loop() {
  uint32_t sum = 0;
  for (int i = 0; i < 32; i++) {
    sum += analogReadMilliVolts(PIN_PROBE);
    delay(2);
  }
  uint32_t mv = sum / 32;
  Serial.printf("[08] P32 %lu mV -> %s\n", (unsigned long)mv,
                mv < SHORT_MV ? "합선 의심 (또는 GND에 직접 연결)" : "직접 합선 아님");
  delay(1000);
}

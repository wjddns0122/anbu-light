// 6단계: 스피커. VCC -> P26 V, GND -> P26 G, BCLK -> P26 S, LRC -> P25 S, DIN -> P33 S
#include <ESP_I2S.h>

const int PIN_BCLK = 26;
const int PIN_LRC = 25;
const int PIN_DIN = 33;
const int SAMPLE_RATE = 16000;
const int16_t VOLUME = 3000;  // 최대 32767.

I2SClass i2s;
bool ready = false;

void tone16(int hz, int ms) {
  int16_t frame[2];
  int total = SAMPLE_RATE * ms / 1000;
  for (int i = 0; i < total; i++) {
    float phase = 2.0f * PI * hz * i / SAMPLE_RATE;
    frame[0] = frame[1] = (int16_t)(VOLUME * sinf(phase));
    i2s.write((const uint8_t *)frame, sizeof(frame));
  }
}

void silence(int ms) {
  int16_t frame[2] = {0, 0};
  for (int i = 0; i < SAMPLE_RATE * ms / 1000; i++) i2s.write((const uint8_t *)frame, sizeof(frame));
}

void setup() {
  Serial.begin(115200);
  delay(500);
  i2s.setPins(PIN_BCLK, PIN_LRC, PIN_DIN);
  ready = i2s.begin(I2S_MODE_STD, SAMPLE_RATE, I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_STEREO);
  if (!ready) Serial.println("[06] I2S 초기화 실패");
}

void loop() {
  if (!ready) {
    delay(1000);
    return;
  }
  Serial.println("[06] 도 - 미 - 솔");
  tone16(523, 400);
  tone16(659, 400);
  tone16(784, 400);
  silence(2000);
  Serial.println("[06] 점점 높아지는 세 음이 깨끗하게 들리면 통과");
}

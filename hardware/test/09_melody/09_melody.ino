// 스피커 시연: 베토벤 "환희의 송가" 앞부분. 배선은 06_speaker와 같다.
#include <ESP_I2S.h>

const int PIN_BCLK = 26;
const int PIN_LRC = 25;
const int PIN_DIN = 33;
const int SAMPLE_RATE = 16000;
const int VOLUME = 3000;  // 최대 32767. 8000에서는 소리가 깨지게 들렸다.
const int BEAT_MS = 380;

const int C4 = 262, D4 = 294, E4 = 330, F4 = 349, G4 = 392;

struct Note {
  int hz;
  float beats;
};

const Note SONG[] = {
  {E4, 1}, {E4, 1}, {F4, 1}, {G4, 1}, {G4, 1}, {F4, 1}, {E4, 1}, {D4, 1},
  {C4, 1}, {C4, 1}, {D4, 1}, {E4, 1}, {E4, 1.5}, {D4, 0.5}, {D4, 2},
  {E4, 1}, {E4, 1}, {F4, 1}, {G4, 1}, {G4, 1}, {F4, 1}, {E4, 1}, {D4, 1},
  {C4, 1}, {C4, 1}, {D4, 1}, {E4, 1}, {D4, 1.5}, {C4, 0.5}, {C4, 2},
};

I2SClass i2s;
bool ready = false;

void play(int hz, int ms) {
  int16_t frame[2];
  int total = SAMPLE_RATE * ms / 1000;
  int fade = SAMPLE_RATE / 50;  // 20 ms. 음 시작과 끝의 딱딱 소리를 줄인다.
  for (int i = 0; i < total; i++) {
    float gain = 1.0f;
    if (i < fade) gain = (float)i / fade;
    else if (total - i < fade) gain = (float)(total - i) / fade;
    float phase = 2.0f * PI * hz * i / SAMPLE_RATE;
    // 배음을 조금 섞어 작은 스피커에서도 잘 들리게 한다.
    float wave = 0.75f * sinf(phase) + 0.25f * sinf(2 * phase);
    frame[0] = frame[1] = (int16_t)(VOLUME * gain * wave);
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
  if (!ready) {
    Serial.println("[09] I2S 초기화 실패");
    return;
  }
  Serial.println("[09] 연주 시작");
  for (const Note &n : SONG) play(n.hz, (int)(n.beats * BEAT_MS));
  silence(500);
  Serial.println("[09] 끝. 다시 들으려면 EN 버튼");
}

void loop() {
  if (ready) silence(100);
}

// 5단계: LED 링. 5V -> P18 V, Data Input -> P18 S, Ground -> P18 G
// 별도 라이브러리 없이 ESP32의 RMT 기능으로 신호를 만든다.
// 실물 링 칩은 SKC6812(RGB). WS2812와 함께 허용되는 타이밍을 쓴다.
const int PIN_RING = 18;
const int LED_COUNT = 16;
const uint8_t LEVEL = 60;  // 255의 약 24%. 30%(76)를 넘기지 않는다.

uint8_t pixels[LED_COUNT][3];  // R, G, B
rmt_data_t symbols[LED_COUNT * 24];

void show() {
  int n = 0;
  for (int i = 0; i < LED_COUNT; i++) {
    uint32_t grb = ((uint32_t)pixels[i][1] << 16) | ((uint32_t)pixels[i][0] << 8) | pixels[i][2];
    for (int bit = 23; bit >= 0; bit--) {
      bool one = grb & (1UL << bit);
      symbols[n].level0 = 1;
      symbols[n].duration0 = one ? 7 : 3;  // 1칸 = 0.1us
      symbols[n].level1 = 0;
      symbols[n].duration1 = one ? 6 : 9;
      n++;
    }
  }
  rmtWrite(PIN_RING, symbols, n, RMT_WAIT_FOR_EVER);
  delayMicroseconds(300);  // 다음 전송 전 휴지 시간
}

void fill(uint8_t r, uint8_t g, uint8_t b) {
  for (int i = 0; i < LED_COUNT; i++) {
    pixels[i][0] = r;
    pixels[i][1] = g;
    pixels[i][2] = b;
  }
  show();
}

bool ready = false;

void setup() {
  Serial.begin(115200);
  delay(500);
  ready = rmtInit(PIN_RING, RMT_TX_MODE, RMT_MEM_NUM_BLOCKS_1, 10000000);
  if (!ready) Serial.println("[05] RMT 초기화 실패");
}

void loop() {
  if (!ready) {
    delay(1000);
    return;
  }
  Serial.println("[05] 전체 빨강");
  fill(LEVEL, 0, 0);
  delay(2000);
  Serial.println("[05] 전체 초록");
  fill(0, LEVEL, 0);
  delay(2000);
  Serial.println("[05] 전체 파랑");
  fill(0, 0, LEVEL);
  delay(2000);
  Serial.println("[05] 흰 점 1개가 한 바퀴");
  for (int i = 0; i < LED_COUNT; i++) {
    fill(0, 0, 0);
    pixels[i][0] = pixels[i][1] = pixels[i][2] = LEVEL;
    show();
    delay(150);
  }
  Serial.println("[05] 색 순서가 맞고 16칸이 모두 켜졌으면 통과");
}

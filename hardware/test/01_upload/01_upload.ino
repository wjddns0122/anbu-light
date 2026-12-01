// 1단계: 업로드 확인. 모듈은 아무것도 연결하지 않는다.
void setup() {
  Serial.begin(115200);
  delay(500);
}

void loop() {
  static uint32_t count = 0;
  Serial.printf("[01] 업로드 성공 %lu초 / 칩 %s / 플래시 %lu MB\n",
                (unsigned long)count++, ESP.getChipModel(),
                (unsigned long)(ESP.getFlashChipSize() / (1024 * 1024)));
  delay(1000);
}

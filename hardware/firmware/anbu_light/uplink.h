// 원본 기록을 모아 서버로 보낸다. 형식은 hardware/데이터_약속.md.
// 보내기는 별도 태스크에서 해서 통신이 느려도 버튼과 음성은 멈추지 않는다.
// 아직 못 보낸 기록은 RAM에만 있어 전원이 꺼지면 사라진다.
#pragma once
#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include <WiFi.h>
#include <sys/time.h>
#include "cloud.h"
#include "secrets.h"

enum RecordType : uint8_t { REC_MOTION, REC_BUTTON, REC_ENV, REC_EVENT };

struct Record {
  uint32_t seq;
  uint32_t ms;  // 기록한 때의 millis()
  const char *name;  // REC_EVENT 이름 (문자열 상수만)
  float temp;
  float hum;
  int16_t value;  // 움직임·버튼 0/1, 온습도는 흉내값 여부, 사건은 부가 번호
  RecordType type;
};

const int QUEUE_SIZE = 2000;  // 넘치면 가장 오래된 것부터 버린다
const int BATCH_SIZE = 60;
const uint32_t SEND_PERIOD_MS = 10000;

static Record queueData[QUEUE_SIZE];
static uint32_t firstSeq = 1;  // 아직 못 보낸 가장 오래된 번호
static uint32_t nextSeq = 1;
static uint32_t droppedCount = 0;
static uint32_t bootId = 0;
static bool uplinkTestMode = true;
static SemaphoreHandle_t queueLock = nullptr;

void uplinkPush(RecordType type, int value = 0, const char *name = nullptr, float temp = 0, float hum = 0) {
  if (!queueLock) return;
  xSemaphoreTake(queueLock, portMAX_DELAY);
  queueData[nextSeq % QUEUE_SIZE] = {nextSeq, millis(), name, temp, hum, (int16_t)value, type};
  nextSeq++;
  if (nextSeq - firstSeq > QUEUE_SIZE) {
    firstSeq++;
    droppedCount++;
  }
  xSemaphoreGive(queueLock);
}

bool clockReady() { return time(nullptr) > 1700000000; }

static void appendRecord(String &json, const Record &r, int64_t nowEpochMs, uint32_t nowMs) {
  char buf[200];
  int n = snprintf(buf, sizeof(buf), "{\"seq\":%lu,\"uptime_ms\":%lu,", (unsigned long)r.seq, (unsigned long)r.ms);
  if (nowEpochMs > 0) {
    n += snprintf(buf + n, sizeof(buf) - n, "\"t_ms\":%lld,", nowEpochMs - (int64_t)(uint32_t)(nowMs - r.ms));
  } else {
    n += snprintf(buf + n, sizeof(buf) - n, "\"t_ms\":null,");  // 시각을 아직 못 맞춤
  }
  switch (r.type) {
    case REC_MOTION: snprintf(buf + n, sizeof(buf) - n, "\"type\":\"motion\",\"value\":%d}", r.value); break;
    case REC_BUTTON: snprintf(buf + n, sizeof(buf) - n, "\"type\":\"button\",\"value\":%d}", r.value); break;
    case REC_ENV:
      snprintf(buf + n, sizeof(buf) - n, "\"type\":\"env\",\"temp_c\":%.2f,\"humidity\":%.2f,\"simulated\":%s}",
               r.temp, r.hum, r.value ? "true" : "false");
      break;
    case REC_EVENT:
      snprintf(buf + n, sizeof(buf) - n, "\"type\":\"event\",\"name\":\"%s\",\"value\":%d}", r.name, r.value);
      break;
  }
  json += buf;
}

static bool sendBatch() {
  static Record batch[BATCH_SIZE];
  xSemaphoreTake(queueLock, portMAX_DELAY);
  int count = 0;
  for (uint32_t s = firstSeq; s < nextSeq && count < BATCH_SIZE; s++) batch[count++] = queueData[s % QUEUE_SIZE];
  uint32_t dropped = droppedCount;
  xSemaphoreGive(queueLock);
  if (count == 0) return true;

  int64_t nowEpochMs = 0;
  uint32_t nowMs = millis();
  if (clockReady()) {
    timeval tv;
    gettimeofday(&tv, nullptr);
    nowEpochMs = (int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
  }
  String json;
  json.reserve(count * 150 + 200);
  char head[200];
  snprintf(head, sizeof(head),
           "{\"device_id\":\"%s\",\"boot_id\":%lu,\"fw\":\"0.3.0\",\"test_mode\":%s,\"dropped\":%lu,\"records\":[",
           DEVICE_ID, (unsigned long)bootId, uplinkTestMode ? "true" : "false", (unsigned long)dropped);
  json += head;
  for (int i = 0; i < count; i++) {
    if (i) json += ',';
    appendRecord(json, batch[i], nowEpochMs, nowMs);
  }
  json += "]}";

  // CLOUD_URL이 있으면 인증서를 검증하는 HTTPS, 없으면 같은 Wi-Fi의 Mac(HTTP)
  bool cloud = CLOUD_URL[0] != '\0';
  NetworkClientSecure secure;  // http보다 오래 살아야 하므로 먼저 만든다
  HTTPClient http;
  http.setConnectTimeout(8000);
  http.setTimeout(10000);
  if (cloud) {
    secure.setCACert(CLOUD_CA);
    secure.setHandshakeTimeout(10);
    if (!http.begin(secure, CLOUD_URL)) return false;
  } else if (!http.begin(COLLECTOR_URL)) {
    return false;
  }
  http.addHeader("Content-Type", "application/json");
  http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.POST(json);
  http.end();

  if (code == 200) {
    uint32_t sentUpTo = batch[count - 1].seq + 1;
    xSemaphoreTake(queueLock, portMAX_DELAY);
    if (sentUpTo > firstSeq) firstSeq = sentUpTo;
    xSemaphoreGive(queueLock);
  }
  Serial.printf("uplink code=%d count=%d pending=%lu\n", code, count, (unsigned long)(nextSeq - firstSeq));
  return code == 200;
}

static void uplinkTask(void *) {
  uint32_t lastTry = 0;
  bool wasConnected = false;
  bool more = false;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(500));
    bool connected = WiFi.status() == WL_CONNECTED;
    if (connected != wasConnected) {
      wasConnected = connected;
      Serial.printf("uplink wifi=%d\n", connected ? 1 : 0);
    }
    if (!connected) continue;
    if (CLOUD_URL[0] != '\0' && !clockReady()) continue;  // 인증서 확인에는 맞는 시각이 필요하다
    if (!more && millis() - lastTry < SEND_PERIOD_MS && nextSeq - firstSeq < BATCH_SIZE) continue;
    lastTry = millis();
    more = sendBatch() && nextSeq > firstSeq;  // 밀린 것이 있으면 이어서 보낸다
  }
}

void uplinkBegin(bool testMode) {
  uplinkTestMode = testMode;
  queueLock = xSemaphoreCreateMutex();
  if (String(WIFI_SSID).startsWith("여기에")) {
    Serial.println("uplink disabled: secrets.h에 Wi-Fi 이름과 비밀번호를 적으세요");
    bootId = esp_random() & 0x7fffffff;
    return;
  }
  WiFi.mode(WIFI_STA);
  // USB 전원에서 무선을 켜면 전압이 떨어져 재부팅이 반복됐다. 송신 출력을 낮춰 전류를 줄인다.
  WiFi.setTxPower(WIFI_POWER_8_5dBm);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  WiFi.setTxPower(WIFI_POWER_8_5dBm);
  bootId = esp_random() & 0x7fffffff;  // 무선을 켠 뒤라야 난수가 고르다
  configTime(9 * 3600, 0, "kr.pool.ntp.org", "time.google.com");
  xTaskCreatePinnedToCore(uplinkTask, "uplink", 12288, nullptr, 1, nullptr, 0);
}

// 원본 기록을 모아 서버로 보낸다. 형식은 hardware/데이터_약속.md.
// 보내기는 별도 태스크에서 해서 통신이 느려도 버튼과 음성은 멈추지 않는다.
// 아직 못 보낸 기록은 RAM에만 있어 전원이 꺼지면 사라진다.
// 200 응답 본문(약속 I2, docs/기기_통신/02_응답.md)에서 alerts[].notified와 commands[]의 alert_closed를 읽어
// 메인 루프에 넘긴다 (uplinkTakeNote). 상태는 메인 루프만 바꾼다.
#pragma once
#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include <WiFi.h>
#include <sys/time.h>
#include "cloud.h"
#include "family_voice.h"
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
static volatile bool sendSoon = false;  // 알림 기록은 10초를 기다리지 않고 바로 보낸다

// 서버 응답에서 읽은 것. 보내기 태스크가 넣고 메인 루프가 꺼낸다.
enum NoteKind : uint8_t { NOTE_ALERT, NOTE_CLOSE, NOTE_VOICE };
struct UplinkNote {
  NoteKind kind;
  bool notified;  // NOTE_ALERT: 서버가 알림을 만들었고 보호자가 1명 이상 있음
  int8_t code;    // NOTE_VOICE: FamilyResult
  uint32_t seq;   // NOTE_ALERT: 그 기록의 seq, NOTE_CLOSE: 닫힌 알림 기록의 seq (지금 부팅 것만), NOTE_VOICE: 음성 번호
};
static QueueHandle_t noteQueue = nullptr;

// 기록을 넣고 그 seq를 돌려준다 (H4가 마지막 알림 기록의 seq를 기억하는 데 쓴다). 대기열이 없으면 0.
uint32_t uplinkPush(RecordType type, int value = 0, const char *name = nullptr, float temp = 0, float hum = 0) {
  if (!queueLock) return 0;
  xSemaphoreTake(queueLock, portMAX_DELAY);
  uint32_t seq = nextSeq;
  queueData[nextSeq % QUEUE_SIZE] = {nextSeq, millis(), name, temp, hum, (int16_t)value, type};
  nextSeq++;
  if (nextSeq - firstSeq > QUEUE_SIZE) {
    firstSeq++;
    droppedCount++;
  }
  xSemaphoreGive(queueLock);
  return seq;
}

void uplinkSendSoon() { sendSoon = true; }

bool uplinkTakeNote(UplinkNote &note) { return noteQueue && xQueueReceive(noteQueue, &note, 0) == pdTRUE; }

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

// ---- 200 응답 읽기 ----
// 필요한 두 배열(alerts, commands)만 읽는다. 둘 다 값 안에 { } [ ]가 없는 평평한 객체의 배열이다.
// 형식이 예상과 다르면 그 항목을 건너뛴다 (기록 보내기는 그대로 성공으로 본다).
static int skipSpace(const String &s, int i) {
  while (i < (int)s.length() && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++;
  return i;
}

// "key": 뒤의 값이 시작하는 위치. 없으면 -1.
static int valueAt(const String &s, const char *key, int from = 0) {
  String k = String("\"") + key + "\"";
  int i = s.indexOf(k, from);
  if (i < 0) return -1;
  i = skipSpace(s, i + k.length());
  if (i >= (int)s.length() || s[i] != ':') return -1;
  return skipSpace(s, i + 1);
}

static bool numberIn(const String &obj, const char *key, int64_t &out) {
  int i = valueAt(obj, key);
  if (i < 0) return false;
  bool neg = i < (int)obj.length() && obj[i] == '-';
  if (neg) i++;
  if (i >= (int)obj.length() || !isdigit((unsigned char)obj[i])) return false;
  int64_t v = 0;
  while (i < (int)obj.length() && isdigit((unsigned char)obj[i]) && v < 1000000000000LL) v = v * 10 + (obj[i++] - '0');
  out = neg ? -v : v;
  return true;
}

static bool trueIn(const String &obj, const char *key) {
  int i = valueAt(obj, key);
  return i >= 0 && obj.startsWith("true", i);
}

static bool stringIs(const String &obj, const char *key, const char *value) {
  int i = valueAt(obj, key);
  return i >= 0 && obj.startsWith(String("\"") + value + "\"", i);
}

static void pushNote(NoteKind kind, uint32_t seq, bool notified, int8_t code = 0) {
  UplinkNote n = {kind, notified, code, seq};
  if (noteQueue) xQueueSend(noteQueue, &n, 0);
}

static void readObjects(const String &body, const char *key, void (*each)(const String &)) {
  int i = valueAt(body, key);
  if (i < 0 || body[i] != '[') return;  // 없거나 null이면 건너뛴다
  i++;
  for (;;) {
    i = skipSpace(body, i);
    if (i >= (int)body.length() || body[i] == ']') return;
    if (body[i] == ',') {
      i++;
      continue;
    }
    if (body[i] != '{') return;
    int end = body.indexOf('}', i);
    if (end < 0) return;
    each(body.substring(i, end + 1));
    i = end + 1;
  }
}

static void readAlert(const String &o) {
  int64_t seq;
  if (numberIn(o, "seq", seq) && seq > 0) pushNote(NOTE_ALERT, (uint32_t)seq, trueIn(o, "notified"));
}

static void readCommand(const String &o) {
  int64_t boot, seq;
  if (!stringIs(o, "type", "alert_closed") || !numberIn(o, "boot_id", boot) || !numberIn(o, "seq", seq)) return;
  if (boot != (int64_t)bootId || seq <= 0) return;  // 다른 부팅의 명령은 무시한다
  pushNote(NOTE_CLOSE, (uint32_t)seq, false);
}

// voice: null이면 false. {version, url}이면 url이 null인지와 함께 돌려준다 (I2 5절)
static bool readVoice(const String &body, uint32_t &version, bool &hasUrl, String &url) {
  int i = valueAt(body, "voice");
  if (i < 0 || body[i] != '{') return false;
  int end = body.indexOf('}', i);
  if (end < 0) return false;
  String o = body.substring(i, end + 1);
  int64_t v;
  if (!numberIn(o, "version", v) || v < 0 || v > 2147483647LL) return false;
  version = (uint32_t)v;
  url = "";
  hasUrl = false;
  int u = valueAt(o, "url");
  if (u < 0) return false;
  if (o[u] != '"') return true;  // null
  for (int k = u + 1; k < (int)o.length(); k++) {
    char c = o[k];
    if (c == '"') {
      hasUrl = url.length() > 0;
      return true;
    }
    if (c == '\\' && k + 1 < (int)o.length()) c = o[++k];  // \/ 같은 이스케이프
    url += c;
  }
  return false;  // 닫는 따옴표가 없다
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
           "{\"device_id\":\"%s\",\"boot_id\":%lu,\"fw\":\"0.6.0\",\"test_mode\":%s,\"dropped\":%lu,"
           "\"voice_version\":%lu,\"records\":[",
           DEVICE_ID, (unsigned long)bootId, uplinkTestMode ? "true" : "false", (unsigned long)dropped,
           (unsigned long)familyVersion);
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
  String body = code == 200 ? http.getString() : String();
  http.end();
  uint32_t voiceVersion = 0;
  bool voiceHasUrl = false;
  String voiceUrl;
  bool voiceGot = false;
  if (code == 200) {
    readObjects(body, "alerts", readAlert);
    readObjects(body, "commands", readCommand);
    voiceGot = readVoice(body, voiceVersion, voiceHasUrl, voiceUrl);
  }

  if (code == 200) {
    uint32_t sentUpTo = batch[count - 1].seq + 1;
    xSemaphoreTake(queueLock, portMAX_DELAY);
    if (sentUpTo > firstSeq) firstSeq = sentUpTo;
    xSemaphoreGive(queueLock);
  }
  Serial.printf("uplink code=%d count=%d pending=%lu\n", code, count, (unsigned long)(nextSeq - firstSeq));
  if (voiceGot) {  // 기록 확인을 마친 뒤 내려받는다 (몇 초 걸림, 그동안 보내기는 쉰다)
    int r = familyApply(voiceVersion, voiceHasUrl, voiceUrl);
    if (r != FAMILY_NONE) pushNote(NOTE_VOICE, voiceVersion, false, (int8_t)r);
  }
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
    if (!more && !sendSoon && millis() - lastTry < SEND_PERIOD_MS && nextSeq - firstSeq < BATCH_SIZE) continue;
    sendSoon = false;
    lastTry = millis();
    more = sendBatch() && nextSeq > firstSeq;  // 밀린 것이 있으면 이어서 보낸다
  }
}

// Wi-Fi 연결은 wifi_setup.h가 맡는다. wifiBegin()으로 무선을 켠 뒤에 부른다.
// (USB 전원에서 무선을 켜면 전압이 떨어져 재부팅이 반복됐다. 그래서 wifi_setup.h는 송신 출력을 8.5dBm으로 낮춘다.)
void uplinkBegin(bool testMode) {
  uplinkTestMode = testMode;
  queueLock = xSemaphoreCreateMutex();
  noteQueue = xQueueCreate(16, sizeof(UplinkNote));
  bootId = esp_random() & 0x7fffffff;  // 무선을 켠 뒤라야 난수가 고르다
  configTime(9 * 3600, 0, "kr.pool.ntp.org", "time.google.com");
  xTaskCreatePinnedToCore(uplinkTask, "uplink", 12288, nullptr, 1, nullptr, 0);
}

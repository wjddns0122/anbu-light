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
#include "life_settings.h"
#include "secrets.h"
#include "version.h"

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

// 대기열은 둘이다. 넘치면 움직임·버튼·온습도부터 버리고 사건 기록은 지킨다 (I2 8절 7번).
// 각 대기열 안에서는 가장 오래된 것부터 버린다. 묶음은 두 대기열을 seq 순서로 섞어 만든다.
const int SENSOR_QUEUE_SIZE = 1800;
const int EVENT_QUEUE_SIZE = 200;
const int BATCH_SIZE = 60;
const uint32_t SEND_PERIOD_MS = 10000;
// 응답 코드별 다시 보내기 (I2 8절 8번, docs/기기_통신/01_요청.md 5.1절)
const uint32_t RETRY_MAX_MS = 60000;       // 500·시간 초과: 10 → 20 → 40 → 60초
const uint32_t AUTH_RETRY_MS = 5UL * 60 * 1000;  // 401·403·404: 5분마다

struct RecordQueue {
  Record *data;
  uint32_t size;
  uint32_t first;  // 아직 못 보낸 가장 오래된 칸 (늘기만 한다)
  uint32_t next;
};
static Record sensorData[SENSOR_QUEUE_SIZE];
static Record eventData[EVENT_QUEUE_SIZE];
static RecordQueue sensorQueue = {sensorData, SENSOR_QUEUE_SIZE, 0, 0};
static RecordQueue eventQueue = {eventData, EVENT_QUEUE_SIZE, 0, 0};
static uint32_t nextSeq = 1;
static uint32_t droppedCount = 0;
static volatile bool authFault = false;  // 401·403·404가 이어지는 중 (토큰·기기 등록 문제)
static uint32_t bootId = 0;
static bool uplinkTestMode = true;
static SemaphoreHandle_t queueLock = nullptr;

// TLS는 한 번에 하나만 연다. 연결 하나에 45~50 KB가 들고(코어의 mbedTLS 버퍼가 16 KB×2로 고정), 둘은 힙에 들어가지 않는다
// (12.27 실측: 쉴 때 빈 힙 115 KB, 둘째 TLS는 PSA_ERROR_INSUFFICIENT_MEMORY -141).
// 보내기(가족 음성 내려받기 포함)와 음성 바로 보내기(H13)가 이 잠금을 나눠 쓴다.
// 음성 바로 보내기의 롱 폴링(최대 25초 대기)은 netWanted를 보면 바로 끊고 물러나므로, 보내기는 기다리지 않는다.
// 음성을 받으면서 트는 동안(최대 32초)은 보내기가 기다린다. 알림이 시작되면 재생을 멈추므로(pushAbort) 곧 풀린다.
static SemaphoreHandle_t netLock = nullptr;
static volatile bool netWanted = false;
const uint32_t NET_WAIT_MS = 40000;
static bool netTake(uint32_t waitMs) { return xSemaphoreTake(netLock, pdMS_TO_TICKS(waitMs)) == pdTRUE; }
static void netGive() { xSemaphoreGive(netLock); }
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
  uint32_t seq = nextSeq++;
  RecordQueue &q = type == REC_EVENT ? eventQueue : sensorQueue;
  q.data[q.next % q.size] = {seq, millis(), name, temp, hum, (int16_t)value, type};
  q.next++;
  if (q.next - q.first > q.size) {
    q.first++;
    droppedCount++;
  }
  xSemaphoreGive(queueLock);
  return seq;
}

static uint32_t pendingCount() {  // queueLock 안에서 부르거나, 대략 값이면 그냥 읽는다
  return (sensorQueue.next - sensorQueue.first) + (eventQueue.next - eventQueue.first);
}

bool uplinkFault() { return authFault; }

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

// settings: 생활 시간 (H14, life_settings.h). 항목마다 범위를 보고, 틀린 항목은 지금 값을 둔다
static void readLife(const String &body) {
  int i = valueAt(body, "settings");
  if (i < 0 || body[i] != '{') return;  // 없거나 null
  int end = body.indexOf('}', i);
  if (end < 0) return;
  String o = body.substring(i, end + 1);
  uint16_t from = lifeNightFrom, to = lifeNightTo, idle = lifeIdleMin;
  uint32_t away = 0;  // null이면 집에 계심
  int64_t a, b;
  if (numberIn(o, "night_from_min", a) && numberIn(o, "night_to_min", b) && lifeValidNight(a, b)) {
    from = (uint16_t)a;
    to = (uint16_t)b;
  }
  if (numberIn(o, "idle_limit_min", a) && lifeValidIdle(a)) idle = (uint16_t)a;
  if (numberIn(o, "away_until", a) && a > 1700000000LL && a < 4102444800LL) away = (uint32_t)a;
  lifeApply(from, to, idle, away);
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

// 보낸 묶음을 대기열에서 지운다. 보내는 사이 넘쳐서 first가 이미 지나갔으면 그대로 둔다.
static void ackBatch(uint32_t sensorUpTo, uint32_t eventUpTo, int droppedNow) {
  xSemaphoreTake(queueLock, portMAX_DELAY);
  if ((int32_t)(sensorUpTo - sensorQueue.first) > 0) sensorQueue.first = sensorUpTo;
  if ((int32_t)(eventUpTo - eventQueue.first) > 0) eventQueue.first = eventUpTo;
  droppedCount += droppedNow;
  xSemaphoreGive(queueLock);
}

// 한 묶음을 보내고 HTTP 응답 코드를 돌려준다 (연결 실패는 음수). 보낼 것이 없으면 0.
// 200이면 묶음을 지우고, 400·413 같은 다시 보내도 같은 결과인 코드면 버린다 (I2 8절 8번).
// 두 대기열에서 seq가 작은 것부터 최대 BATCH_SIZE개를 꺼내 담는다 (지우지는 않는다). queueLock 안에서 부른다.
static int takeBatch(Record *batch, uint32_t &si, uint32_t &ei) {
  int count = 0;
  si = sensorQueue.first;
  ei = eventQueue.first;
  while (count < BATCH_SIZE && (si != sensorQueue.next || ei != eventQueue.next)) {
    bool takeEvent;
    if (si == sensorQueue.next) takeEvent = true;
    else if (ei == eventQueue.next) takeEvent = false;
    else takeEvent = eventData[ei % EVENT_QUEUE_SIZE].seq < sensorData[si % SENSOR_QUEUE_SIZE].seq;
    batch[count++] = takeEvent ? eventData[ei++ % EVENT_QUEUE_SIZE] : sensorData[si++ % SENSOR_QUEUE_SIZE];
  }
  return count;
}

static int sendBatch() {
  static Record batch[BATCH_SIZE];
  xSemaphoreTake(queueLock, portMAX_DELAY);
  uint32_t si, ei;
  int count = takeBatch(batch, si, ei);
  uint32_t dropped = droppedCount;
  xSemaphoreGive(queueLock);
  if (count == 0) return 0;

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
           "{\"device_id\":\"%s\",\"boot_id\":%lu,\"fw\":\"" FW_VERSION "\",\"test_mode\":%s,\"dropped\":%lu,"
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
  http.setReuse(false);  // end()에서 TLS를 바로 닫는다. 기본값(재사용)이면 연결이 남아 다음 TLS를 열 메모리가 모자란다
  http.setConnectTimeout(8000);
  http.setTimeout(10000);
  if (cloud) {
    secure.setCACert(CLOUD_CA);
    secure.setHandshakeTimeout(10);
    if (!http.begin(secure, CLOUD_URL)) return -100;
  } else if (!http.begin(COLLECTOR_URL)) {
    return -100;
  }
  http.addHeader("Content-Type", "application/json");
  http.addHeader("X-Device-Token", DEVICE_TOKEN);
  uint32_t maxAlloc = ESP.getMaxAllocHeap();
  int code = http.POST(json);
  String body = code == 200 ? http.getString() : String();
  if (code < 0 && cloud) {  // 연결 실패 진단: TLS 오류 번호와 보내기 전 가장 큰 빈 메모리
    char why[2];
    Serial.printf("uplink fail tls=%d max_alloc=%lu rssi=%d\n", secure.lastError(why, sizeof why),
                  (unsigned long)maxAlloc, WiFi.RSSI());
  }
  http.end();
  uint32_t voiceVersion = 0;
  bool voiceHasUrl = false;
  String voiceUrl;
  bool voiceGot = false;
  if (code == 200) {
    readObjects(body, "alerts", readAlert);
    readObjects(body, "commands", readCommand);
    voiceGot = readVoice(body, voiceVersion, voiceHasUrl, voiceUrl);
    readLife(body);
  }

  bool drop = code >= 400 && code < 500 && code != 401 && code != 403 && code != 404 && code != 408 && code != 429;
  if (code == 200) ackBatch(si, ei, 0);
  else if (drop) ackBatch(si, ei, count);  // 다시 보내도 같은 결과라 버리고 다음 묶음으로
  Serial.printf("uplink code=%d count=%d pending=%lu%s\n", code, count, (unsigned long)pendingCount(),
                drop ? " dropped" : "");
  if (voiceGot) {  // 기록 확인을 마친 뒤 내려받는다 (몇 초 걸림, 그동안 보내기는 쉰다)
    int r = familyApply(voiceVersion, voiceHasUrl, voiceUrl);
    if (r != FAMILY_NONE) pushNote(NOTE_VOICE, voiceVersion, false, (int8_t)r);
  }
  return code;
}

// 응답 코드 → 다음 동작 (I2 8절 8번). 목록에 없는 코드: 429·408·5xx는 500처럼, 403은 401처럼, 그 밖의 4xx는 400처럼.
// 200이 아닌 1xx·2xx·3xx는 실패로 보고 500처럼 다시 보낸다 (성공은 정확히 200).
enum SendNext { NEXT_OK, NEXT_RETRY, NEXT_DROPPED, NEXT_AUTH };
static SendNext classifyCode(int code) {
  if (code == 200) return NEXT_OK;
  if (code == 401 || code == 403 || code == 404) return NEXT_AUTH;
  if (code >= 400 && code < 500 && code != 408 && code != 429) return NEXT_DROPPED;
  return NEXT_RETRY;
}

static void uplinkTask(void *) {
  uint32_t lastTry = 0;
  bool wasConnected = false;
  bool more = false;           // 밀린 것이 있어 이어서 보낸다
  bool failing = false;        // 실패 뒤 기다리는 중
  uint32_t retryAt = 0;
  uint32_t backoff = SEND_PERIOD_MS;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(500));
    bool connected = WiFi.status() == WL_CONNECTED;
    if (connected != wasConnected) {
      wasConnected = connected;
      Serial.printf("uplink wifi=%d\n", connected ? 1 : 0);
    }
    if (!connected) continue;
    if (CLOUD_URL[0] != '\0' && !clockReady()) continue;  // 인증서 확인에는 맞는 시각이 필요하다
    uint32_t now = millis();
    if (failing) {
      // 실패 뒤에는 밀린 기록이 60개를 넘어도 기다린다. 알림 기록(sendSoon)은 한 번 바로 보내 본다 (토큰 문제일 때는 빼고).
      if ((int32_t)(now - retryAt) < 0 && !(sendSoon && !authFault)) continue;
    } else if (!more && !sendSoon && now - lastTry < SEND_PERIOD_MS && pendingCount() < BATCH_SIZE) {
      continue;
    }
    if (pendingCount() == 0) {  // 보낼 것이 없으면 망을 잡지 않는다 (음성 바로 보내기의 대기를 끊지 않게)
      more = false;
      continue;
    }
    bool soon = sendSoon;
    sendSoon = false;
    lastTry = now;
    netWanted = true;
    bool got = netTake(NET_WAIT_MS);
    netWanted = false;
    if (!got) {
      sendSoon = soon;
      Serial.println("uplink net_busy");
      continue;
    }
    int code = sendBatch();
    netGive();
    if (code == 0) {  // 보낼 것이 없음
      more = false;
      continue;
    }
    switch (classifyCode(code)) {
      case NEXT_OK:
      case NEXT_DROPPED:
        failing = false;
        authFault = false;
        backoff = SEND_PERIOD_MS;
        more = pendingCount() > 0;
        break;
      case NEXT_RETRY:
        failing = true;
        more = false;
        retryAt = millis() + backoff;
        Serial.printf("uplink retry_in_s=%lu\n", (unsigned long)(backoff / 1000));
        backoff = backoff * 2 > RETRY_MAX_MS ? RETRY_MAX_MS : backoff * 2;
        break;
      case NEXT_AUTH:
        failing = true;
        more = false;
        authFault = true;
        retryAt = millis() + AUTH_RETRY_MS;
        Serial.println("uplink auth_fault retry_in_s=300");
        break;
    }
  }
}

// Wi-Fi 연결은 wifi_setup.h가 맡는다. wifiBegin()으로 무선을 켠 뒤에 부른다.
// (USB 전원에서 무선을 켜면 전압이 떨어져 재부팅이 반복됐다. 그래서 wifi_setup.h는 송신 출력을 8.5dBm으로 낮춘다.)
void uplinkBegin(bool testMode) {
  uplinkTestMode = testMode;
  queueLock = xSemaphoreCreateMutex();
  netLock = xSemaphoreCreateMutex();
  noteQueue = xQueueCreate(16, sizeof(UplinkNote));
  bootId = esp_random() & 0x7fffffff;  // 무선을 켠 뒤라야 난수가 고르다
  configTime(9 * 3600, 0, "kr.pool.ntp.org", "time.google.com");
  xTaskCreatePinnedToCore(uplinkTask, "uplink", 12288, nullptr, 1, nullptr, 0);
}

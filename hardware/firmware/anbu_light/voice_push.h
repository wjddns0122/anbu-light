// 음성 바로 보내기 (H13, PRD D19 · 앱 F12 · 서버 B13, 약속 I1 voice-push).
//
// 보호자가 앱에서 녹음해 보낸 음성(16 kHz 모노 16비트 WAV, 30초 이내)을 받자마자 튼다.
// - 보내기 태스크와 따로 도는 태스크(코어 0)가 서버에 롱 폴링을 연다 (TLS는 보내기와 잠금 netLock을 나눠 쓴다, uplink.h):
//     GET  <CLOUD_URL의 ingest 자리에 voice-push>?device_id=<기기 ID>&wait=25   (헤더 X-Device-Token)
//   200 {"id","url","duration_ms"}가 오면 바로 받기 시작하고, 204면 곧바로 다시 연다. 서버는 새 음성이 생기면 1초 안에 답한다.
//   기다리는 동안 보내기가 망을 원하면(netWanted) 바로 끊고, 보내기가 끝나면 다시 연다.
// - 받은 WAV는 저장하지 않고 고리 버퍼(0.5초)에 넣고, 메인 루프가 "띵동" 뒤 꺼내 튼다 (받으면서 튼다).
//   그래서 늦어지는 것은 전송 시간뿐이다. 버퍼가 비면(망이 느림) 잠깐 무음을 넣고 이어서 튼다.
// - 끝까지 틀면 POST {"device_id","id","event":"played"}, 그 뒤 30초 안에(재생 중 포함) 버튼을 짧게 누르면 "heard".
//   받다가 끊기거나 형식이 틀리면, 또는 재생 중 알림이 시작되면 "failed" (서버는 3번째 실패에만 실패로 본다).
// - 알림·확인 질문·Wi-Fi 설정 모드·다른 소리가 나는 중에는 폴링을 열지 않는다 (메인 루프가 pushAllowed로 알린다).
//   폴링 중에 그런 상태가 되면 받은 음성을 틀지 않고 버린다. 서버가 2분 뒤 다시 준다 (24시간, 3번까지).
// - 밤에도 받은 것은 튼다. 언제 틀지는 앱이 정한다 (서버의 play_after).
// 서명 주소는 시리얼에 찍지 않는다.
#pragma once
#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include "cloud.h"
#include "family_voice.h"

const uint32_t PUSH_WAIT_S = 25;
const uint32_t PUSH_HTTP_TIMEOUT_MS = 35000;      // wait보다 넉넉히
const uint32_t PUSH_MAX_SAMPLES = FAMILY_RATE * 32;  // 32초까지. 앱은 30초 이내로 녹음한다
const uint32_t PUSH_HEARD_MS = 30000;
const uint32_t PUSH_RETRY_MS = 30000;              // 서버 오류·연결 실패 뒤
const uint32_t PUSH_AUTH_RETRY_MS = 5UL * 60 * 1000;  // 401·403·404 (함수가 아직 없을 때 포함)
const uint32_t PUSH_NET_WAIT_MS = 15000;           // 받기·결과 알리기 전에 망 잠금을 기다리는 시간
const int PUSH_YIELD = -300;                       // 보내기에 망을 내주려고 롱 폴링을 끊었다
const size_t PUSH_RING = 8192;                     // 샘플 수 (0.5초). 2의 거듭제곱
const size_t PUSH_PREBUFFER = 4800;                // 0.3초 모이면 틀기 시작한다

// 메인 루프 ↔ 폴링 태스크
static volatile bool pushAllowed = false;   // 메인: 지금 새 음성을 틀 수 있다
static volatile bool pushStartReq = false;  // 태스크: 받기 시작했다, 띵동 뒤 틀어 달라
static volatile bool pushPlaying = false;   // 메인: 고리 버퍼에서 꺼내 트는 중
static volatile bool pushEnded = false;     // 태스크: 받기를 마쳤다 (성공이든 실패든)
static volatile bool pushFinished = false;  // 메인: 버퍼까지 다 틀었다
static volatile bool pushAbort = false;     // 메인: 그만 (알림 시작 등)
static volatile bool pushHeard = false;     // 메인: 재생 중이나 뒤 30초 안에 버튼을 짧게 눌렀다
static volatile uint32_t pushHeardUntil = 0;
static volatile int pushLastHttp = 0;
static String pushUrl;  // 폴링 주소 (기기 ID 포함, 비밀 아님)

// ---- 고리 버퍼 (생산자 1 = 태스크, 소비자 1 = 메인 루프) ----
static int16_t *pushRing = nullptr;  // 16 KB. 정적 메모리(DRAM)에 자리가 없어 켤 때 힙에서 잡는다
static volatile uint32_t pushHead = 0;  // 다음에 쓸 자리 (태스크만 바꾼다)
static volatile uint32_t pushTail = 0;  // 다음에 읽을 자리 (메인만 바꾼다)

static size_t pushRingCount() { return (size_t)(pushHead - pushTail); }

static bool pushRingPop(int16_t &v) {
  if (pushHead == pushTail) return false;
  v = pushRing[pushTail & (PUSH_RING - 1)];
  __sync_synchronize();
  pushTail = pushTail + 1;
  return true;
}

static bool pushRingWrite(void *, const int16_t *s, size_t n) {
  for (size_t i = 0; i < n; i++) {
    uint32_t waitFrom = millis();
    while (pushHead - pushTail >= PUSH_RING) {  // 가득 차면 메인이 꺼낼 때까지 기다린다 (재생 속도에 맞춰진다)
      if (pushAbort) return false;
      if (millis() - waitFrom > 5000) {  // 메인이 5초 동안 꺼내지 않는다
        pushAbort = true;
        return false;
      }
      vTaskDelay(pdMS_TO_TICKS(5));
    }
    pushRing[pushHead & (PUSH_RING - 1)] = s[i];
    __sync_synchronize();
    pushHead = pushHead + 1;
  }
  return !pushAbort;
}

// ---- 응답 읽기 ----
static bool pushStringIn(const String &obj, const char *key, String &out) {
  int i = valueAt(obj, key);  // uplink.h
  if (i < 0 || obj[i] != '"') return false;
  out = "";
  for (int k = i + 1; k < (int)obj.length(); k++) {
    char c = obj[k];
    if (c == '"') return out.length() > 0;
    if (c == '\\' && k + 1 < (int)obj.length()) c = obj[++k];  // \/ 같은 이스케이프
    out += c;
  }
  return false;
}

// ---- HTTP ----
// http(s)를 주소에 맞춰 고른다. 시험 명령 p는 같은 Wi-Fi의 Mac(http)에서 받는다.
static bool pushBeginHttp(HTTPClient &http, NetworkClientSecure &secure, NetworkClient &plain, const String &url) {
  if (url.startsWith("https://")) {
    secure.setCACert(CLOUD_CA);
    secure.setHandshakeTimeout(10);
    return http.begin(secure, url);
  }
  return http.begin(plain, url);
}

// 롱 폴링 한 번 (망 잠금을 잡은 채로 부른다). 200이면 id·url을 채운다.
// 돌려주는 값은 HTTP 코드, 연결 실패는 음수, 보내기에 망을 내주려고 끊었으면 PUSH_YIELD.
// HTTPClient는 응답을 기다리는 동안 끊을 수 없어서 요청을 직접 쓴다 (HTTP/1.0: 조각 전송 없이 받고 서버가 닫는다).
static int pushPoll(String &id, String &url) {
  // 시험 명령 q는 같은 Wi-Fi의 Mac(http)으로 폴링한다
  bool tls = pushUrl.startsWith("https://");
  int hostAt = tls ? 8 : (pushUrl.startsWith("http://") ? 7 : -1);
  int pathAt = hostAt < 0 ? -1 : pushUrl.indexOf('/', hostAt);
  if (pathAt < 0) return -100;
  String host = pushUrl.substring(hostAt, pathAt);
  uint16_t port = tls ? 443 : 80;
  int colon = host.indexOf(':');
  if (colon >= 0) {
    port = (uint16_t)host.substring(colon + 1).toInt();
    host = host.substring(0, colon);
  }
  NetworkClientSecure tlsClient;
  NetworkClient plainClient;
  NetworkClient &secure = tls ? (NetworkClient &)tlsClient : plainClient;
  if (tls) {
    tlsClient.setCACert(CLOUD_CA);
    tlsClient.setHandshakeTimeout(10);
  }
  if (!secure.connect(host.c_str(), port, 8000)) return -1;
  secure.print(String("GET ") + pushUrl.substring(pathAt) + " HTTP/1.0\r\nHost: " + host + "\r\nX-Device-Token: " +
               DEVICE_TOKEN + "\r\nConnection: close\r\n\r\n");
  uint32_t t0 = millis();
  while (!secure.available()) {
    if (netWanted) {
      secure.stop();
      Serial.printf("push poll yield after_ms=%lu\n", (unsigned long)(millis() - t0));
      return PUSH_YIELD;
    }
    if (!secure.connected() || millis() - t0 > PUSH_HTTP_TIMEOUT_MS) {
      secure.stop();
      return -11;  // 응답 없음 (HTTPC_ERROR_READ_TIMEOUT와 같은 값)
    }
    vTaskDelay(pdMS_TO_TICKS(50));
  }
  secure.setTimeout(5000);
  String status = secure.readStringUntil('\n');  // HTTP/1.1 200 OK
  int sp = status.indexOf(' ');
  int code = sp > 0 ? status.substring(sp + 1).toInt() : 0;
  if (code <= 0) code = -200;
  for (int i = 0; i < 40; i++) {  // 머리를 건너뛴다 (빈 줄까지)
    String h = secure.readStringUntil('\n');
    if (h.length() <= 1) break;
  }
  if (code == 200) {
    String body;
    uint32_t t1 = millis();
    while ((secure.connected() || secure.available()) && body.length() < 2048 && millis() - t1 < 5000) {
      int c = secure.read();
      if (c < 0) {
        vTaskDelay(pdMS_TO_TICKS(5));
        continue;
      }
      body += (char)c;
    }
    if (!pushStringIn(body, "id", id) || !pushStringIn(body, "url", url)) code = -200;  // 형식이 틀림
  }
  secure.stop();
  return code;
}

// 결과 알리기 (망 잠금을 잡은 채로 부른다)
static int pushAckNet(const String &id, const char *event) {
  NetworkClientSecure secure;
  NetworkClient plain;
  HTTPClient http;
  http.setReuse(false);  // end()에서 TLS를 바로 닫는다. 기본값(재사용)이면 연결이 남아 다음 TLS를 열 메모리가 모자란다
  http.setConnectTimeout(8000);
  http.setTimeout(10000);
  if (!pushBeginHttp(http, secure, plain, pushUrl.substring(0, pushUrl.indexOf('?')))) return -100;
  http.addHeader("Content-Type", "application/json");
  http.addHeader("X-Device-Token", DEVICE_TOKEN);
  String body = String("{\"device_id\":\"") + DEVICE_ID + "\",\"id\":\"" + id + "\",\"event\":\"" + event + "\"}";
  int code = http.POST(body);
  http.end();
  return code;
}

static int pushAck(const String &id, const char *event) {
  int code = -400;  // 망 잠금을 얻지 못함
  if (netTake(PUSH_NET_WAIT_MS)) {
    code = pushAckNet(id, event);
    netGive();
  }
  Serial.printf("push ack event=%s code=%d\n", event, code);
  return code;
}

// url의 WAV를 받아 고리 버퍼에 넣는다 (망 잠금을 잡은 채로 부른다). 돌려주는 값은 FamilyResult (family_voice.h)
static int pushStreamNet(const String &url) {
  int result = FAMILY_ERR_HTTP;
  NetworkClientSecure secure;
  NetworkClient plain;
  HTTPClient http;
  http.setReuse(false);  // end()에서 TLS를 바로 닫는다
  http.setConnectTimeout(8000);
  http.setTimeout(10000);
  http.useHTTP10(true);  // 조각 전송(chunked)을 받지 않게 한다
  if (pushBeginHttp(http, secure, plain, url)) {
    pushLastHttp = http.GET();
    uint32_t samples = 0;
    uint16_t peak = 0;
    if (pushLastHttp == 200)
      result = wavCopy(familyStreamRead, http.getStreamPtr(), pushRingWrite, nullptr, samples, peak, PUSH_MAX_SAMPLES);
    Serial.printf("push stream http=%d result=%d samples=%lu\n", pushLastHttp, result, (unsigned long)samples);
    http.end();
  }
  return result;
}

static int pushStream(const String &url) {
  if (!netTake(PUSH_NET_WAIT_MS)) {
    Serial.println("push stream net_busy");
    return FAMILY_ERR_BUSY;
  }
  int result = pushStreamNet(url);
  netGive();
  return result;
}

// 받기 → 메인에 틀어 달라고 하기 → 다 틀 때까지 기다리기 → 결과 알리기
static void pushPlay(const String &id, const String &url) {
  pushHead = 0;
  pushTail = 0;
  pushEnded = false;
  pushFinished = false;
  pushAbort = false;
  pushHeard = false;
  pushHeardUntil = 0;
  pushStartReq = true;
  int r = pushStream(url);
  pushEnded = true;
  uint32_t t0 = millis();
  while (!pushFinished && !pushAbort && millis() - t0 < 60000) vTaskDelay(pdMS_TO_TICKS(50));
  // 무음(ERR_SHORT)도 끝까지 받아 튼 것이다. 앱이 무음을 막으므로 형식·끊김만 실패로 본다
  bool ok = pushFinished && !pushAbort && (r == FAMILY_UPDATED || r == FAMILY_ERR_SHORT);
  if (id.length() == 0) return;  // 시험 명령 p
  pushAck(id, ok ? "played" : "failed");
  if (!ok) return;
  uint32_t t1 = millis();
  while (millis() - t1 < PUSH_HEARD_MS + 1000) {
    if (pushHeard) {
      pushAck(id, "heard");
      return;
    }
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}

// 시험 명령 p: 메인 루프가 주소를 채우고 pushTestReq를 켠다
static char pushTestBuf[200];
static volatile bool pushTestReq = false;

static void pushTask(void *) {
  uint32_t retryAt = 0;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(500));
    if (pushTestReq) {
      String u = pushTestBuf;
      pushTestReq = false;
      if (pushAllowed) pushPlay("", u);
      else Serial.println("push test busy");
      continue;
    }
    if (pushUrl.length() == 0 || WiFi.status() != WL_CONNECTED || !clockReady() || !pushAllowed) continue;
    if (retryAt != 0 && (int32_t)(millis() - retryAt) < 0) continue;
    retryAt = 0;
    if (netWanted || !netTake(0)) continue;  // 보내기가 망을 쓰는 중. 끝나면 다시 연다
    String id, url;
    int code = pushPoll(id, url);
    netGive();
    if (code == 204 || code == PUSH_YIELD) continue;
    if (code != 200) {
      bool auth = code == 401 || code == 403 || code == 404;
      retryAt = millis() + (auth ? PUSH_AUTH_RETRY_MS : PUSH_RETRY_MS);
      Serial.printf("push poll code=%d retry_in_s=%lu\n", code, (unsigned long)((auth ? PUSH_AUTH_RETRY_MS : PUSH_RETRY_MS) / 1000));
      continue;
    }
    Serial.printf("push got id=%s\n", id.c_str());
    if (!pushAllowed) {  // 기다리는 사이 알림 등이 시작됐다. 서버가 2분 뒤 다시 준다
      Serial.println("push skipped busy");
      continue;
    }
    pushPlay(id, url);
  }
}

// setup에서 uplinkBegin 뒤에 부른다
void pushBegin() {
  pushRing = (int16_t *)malloc(PUSH_RING * sizeof(int16_t));
  if (!pushRing) {
    Serial.println("event=error part=push_buffer");
    return;
  }
  String base = CLOUD_URL;
  int slash = base.lastIndexOf('/');
  if (base.length() == 0 || slash < 0) {
    Serial.println("push off (no CLOUD_URL)");
  } else {
    pushUrl = base.substring(0, slash + 1) + "voice-push?device_id=" + DEVICE_ID + "&wait=" + String(PUSH_WAIT_S);
  }
  xTaskCreatePinnedToCore(pushTask, "push", 12288, nullptr, 1, nullptr, 0);
}

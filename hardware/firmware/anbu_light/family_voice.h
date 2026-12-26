// 가족 음성 (H9, 약속 I2 5절, PRD S2·F9).
//
// 보호자가 앱에서 녹음한 음성(16 kHz 모노 16비트 WAV, 20초 이내)을 무동작 확인 질문에 쓴다.
// - 기기는 묶음마다 지금 가진 음성 번호 voice_version을 보낸다 (내장 음성만 있으면 0).
// - 서버는 그 번호가 가구의 지금 음성 번호와 다를 때만 응답에 voice {version, url}을 준다.
//   url이 있으면 내려받아 LittleFS /voice.pcm(모노 16비트 샘플만)에 저장하고, 다 받은 뒤에만 번호를 저장한다.
//   url이 null이면 내려받은 음성을 지우고 내장 음성으로 돌아간다.
// - 저장 공간(huge_app의 spiffs 896 KB)에 두 개를 둘 수 없다. 그래서 두 번 받는다.
//   1) 저장하지 않고 받아 형식·길이·크기만 본다. 쓸 수 없으면(형식 틀림, 0.5초 미만, 무음) 옛 음성을 그대로 두고
//      그 번호는 재부팅 전까지 다시 받지 않는다. 받다가 실패하면 옛 음성을 두고 기다렸다가 다시 받는다
//      (1분, 2분, 4분 … 30분까지 늘림. 실패 기록 voice_error가 바로 다음 묶음을 불러 몇 초마다 다시 받던 것을 막는다).
//   2) 통과하면 옛 음성을 지우고 다시 받아 저장한다. 그 사이에는 내장 음성을 쓴다.
//      이때 실패하면(1보다 샘플이 적으면 끊긴 것으로 본다) 번호를 0으로 두어 다음 응답에서 다시 받는다.
// 내려받기는 보내기 태스크(코어 0)에서 하고, 재생은 메인 루프가 한다. familyInUse로 재생 중인 파일을 지우지 않게 한다.
// 내려받는 주소(서명 토큰 포함)는 시리얼에 찍지 않는다.
#pragma once
#include <HTTPClient.h>
#include <LittleFS.h>
#include <NetworkClientSecure.h>
#include <Preferences.h>
#include "cloud.h"

const uint32_t FAMILY_RATE = 16000;
const uint32_t FAMILY_MAX_SAMPLES = FAMILY_RATE * 22;  // 22초까지. 앱은 20초 이내로 녹음한다 (F9). 넘는 부분은 버린다
const uint32_t FAMILY_MIN_SAMPLES = FAMILY_RATE / 2;   // 0.5초보다 짧으면 쓰지 않는다
const char *const FAMILY_PATH = "/voice.pcm";

enum FamilyResult : int8_t {
  FAMILY_NONE = 0,
  FAMILY_UPDATED = 1,
  FAMILY_CLEARED = 2,
  FAMILY_ERR_FS = -1,
  FAMILY_ERR_HTTP = -2,
  FAMILY_ERR_FORMAT = -3,
  FAMILY_ERR_SHORT = -4,
  FAMILY_ERR_WRITE = -5,
  FAMILY_ERR_BUSY = -6,
};

static volatile uint32_t familyVersion = 0;  // 묶음의 voice_version
static volatile bool familyReady = false;    // /voice.pcm을 재생할 수 있다
static volatile bool familyInUse = false;    // 메인 루프가 재생 중이다
static volatile uint16_t familyPeak = 0;     // 저장한 음성의 최대 크기 (재생할 때 크기를 맞춘다)
static uint32_t familyBadVersion = 0;
static volatile bool familyForgotten = false;  // 넘겨주기 초기화 중. 재시작할 때까지 새 음성을 저장하지 않는다
static bool familyFsReady = false;
static int familyLastHttp = 0;
// 실패 진단 (시리얼). 주소는 찍지 않고, 서버와 같은 호스트인지·TLS 오류·받기 전 가장 큰 빈 메모리만 남긴다.
static int familyLastTls = 0;
static bool familyLastSameHost = false;
static uint32_t familyLastMaxAlloc = 0;
static uint32_t familyLastHeap = 0;
// 실패한 뒤 다시 받기까지 기다림 (기기 쪽에서만 씀)
static const uint32_t FAMILY_RETRY_MIN_MS = 60UL * 1000;
static const uint32_t FAMILY_RETRY_MAX_MS = 30UL * 60 * 1000;
static uint32_t familyRetryGap = 0;  // 0이면 기다리지 않는다
static uint32_t familyRetryFrom = 0;
static uint32_t familyRetryVersion = 0;

// ---- WAV 해석 (기기와 Mac 시험이 같이 쓴다) ----
typedef size_t (*WavRead)(void *ctx, uint8_t *buf, size_t n);  // 최대 n바이트를 읽는다. 끝이면 0
typedef bool (*WavWrite)(void *ctx, const int16_t *samples, size_t n);

static bool wavReadFull(WavRead rd, void *ctx, uint8_t *buf, size_t n) {
  size_t got = 0;
  while (got < n) {
    size_t r = rd(ctx, buf + got, n - got);
    if (r == 0) return false;
    got += r;
  }
  return true;
}

static uint32_t wavLe32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static uint16_t wavLe16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }

// PCM 16비트 16 kHz WAV(모노, 또는 스테레오면 왼쪽)를 모노 샘플로 바꿔 wr에 넘긴다.
// maxSamples를 넘는 부분은 버린다 (가족 음성 22초, 음성 바로 보내기 32초)
static int wavCopy(WavRead rd, void *rctx, WavWrite wr, void *wctx, uint32_t &samples, uint16_t &peak,
                   uint32_t maxSamples = FAMILY_MAX_SAMPLES) {
  samples = 0;
  peak = 0;
  uint8_t head[12];
  if (!wavReadFull(rd, rctx, head, 12) || memcmp(head, "RIFF", 4) != 0 || memcmp(head + 8, "WAVE", 4) != 0)
    return FAMILY_ERR_FORMAT;
  uint16_t channels = 0;
  bool fmtOk = false;
  for (int guard = 0; guard < 32; guard++) {
    uint8_t chunk[8];
    if (!wavReadFull(rd, rctx, chunk, 8)) return FAMILY_ERR_FORMAT;
    uint32_t size = wavLe32(chunk + 4);
    if (memcmp(chunk, "fmt ", 4) == 0) {
      uint8_t f[42];
      if (size < 16 || size > 40 || !wavReadFull(rd, rctx, f, size + (size & 1))) return FAMILY_ERR_FORMAT;
      uint16_t format = wavLe16(f);
      channels = wavLe16(f + 2);
      uint32_t rate = wavLe32(f + 4);
      uint16_t bits = wavLe16(f + 14);
      if (format == 0xFFFE && size >= 26) format = wavLe16(f + 24);  // WAVE_FORMAT_EXTENSIBLE의 하위 형식
      fmtOk = format == 1 && bits == 16 && rate == FAMILY_RATE && (channels == 1 || channels == 2);
      if (!fmtOk) return FAMILY_ERR_FORMAT;
    } else if (memcmp(chunk, "data", 4) == 0) {
      if (!fmtOk) return FAMILY_ERR_FORMAT;
      bool unknown = size == 0 || size == 0xFFFFFFFF;  // 길이를 모르고 쓴 파일이면 끝까지 읽는다
      uint32_t left = size;
      size_t frame = channels * 2;
      uint8_t raw[512];
      int16_t out[256];
      while (unknown || left >= frame) {
        size_t want = sizeof(raw);
        if (!unknown && want > left) want = left;
        want -= want % frame;
        size_t got = 0;
        while (got < want) {
          size_t r = rd(rctx, raw + got, want - got);
          if (r == 0) break;
          got += r;
        }
        bool ended = got < want;
        if (!unknown) left -= got;
        got -= got % frame;
        size_t n = got / frame;
        if (samples + n > maxSamples) n = maxSamples - samples;
        for (size_t i = 0; i < n; i++) {
          int16_t v = (int16_t)wavLe16(raw + i * frame);
          out[i] = v;
          uint16_t a = v < 0 ? (uint16_t)(-(int32_t)v) : (uint16_t)v;
          if (a > peak) peak = a;
        }
        if (n > 0 && !wr(wctx, out, n)) return FAMILY_ERR_WRITE;
        samples += n;
        if (ended || samples >= maxSamples) break;
      }
      if (samples < FAMILY_MIN_SAMPLES || peak < 100) return FAMILY_ERR_SHORT;
      return FAMILY_UPDATED;
    } else {
      uint32_t skip = size + (size & 1);  // LIST 같은 다른 덩어리는 건너뛴다
      uint8_t junk[64];
      while (skip > 0) {
        size_t n = skip > sizeof(junk) ? sizeof(junk) : skip;
        if (!wavReadFull(rd, rctx, junk, n)) return FAMILY_ERR_FORMAT;
        skip -= n;
      }
    }
  }
  return FAMILY_ERR_FORMAT;
}

#ifndef FAMILY_HOST_TEST
// ---- 기기 쪽 ----
static size_t familyStreamRead(void *ctx, uint8_t *buf, size_t n) {
  NetworkClient *s = (NetworkClient *)ctx;
  uint32_t last = millis();
  for (;;) {
    int a = s->available();
    if (a > 0) {
      int r = s->read(buf, n < (size_t)a ? n : (size_t)a);
      if (r > 0) return (size_t)r;
    }
    if (!s->connected()) return 0;
    if (millis() - last > 10000) return 0;
    vTaskDelay(pdMS_TO_TICKS(2));
  }
}

static bool familyFileWrite(void *ctx, const int16_t *samples, size_t n) {
  File *f = (File *)ctx;
  return f->write((const uint8_t *)samples, n * 2) == n * 2;
}

static void familySave(uint32_t version, uint16_t peak) {
  Preferences p;
  p.begin("voice", false);
  p.putUInt("ver", version);
  p.putUShort("peak", peak);
  p.end();
}

// 넘겨주기 초기화 (anbu_light.ino): 가족 음성 파일과 번호를 지운다. 재생 중이 아닐 때 부른다.
void familyForget() {
  familyForgotten = true;
  familyReady = false;
  Preferences p;
  p.begin("voice", false);
  p.clear();
  p.end();
  if (familyFsReady || LittleFS.begin(true)) LittleFS.remove(FAMILY_PATH);
  familyVersion = 0;
  familyPeak = 0;
}

// setup에서 부른다. 저장된 번호와 파일이 둘 다 있어야 가족 음성을 쓴다.
void familyBegin() {
  familyFsReady = LittleFS.begin(true);  // 처음이면 포맷한다
  Preferences p;
  p.begin("voice", true);
  uint32_t v = p.getUInt("ver", 0);
  uint16_t pk = p.getUShort("peak", 0);
  p.end();
  if (v != 0 && pk != 0 && familyFsReady && LittleFS.exists(FAMILY_PATH)) {
    familyVersion = v;
    familyPeak = pk;
    familyReady = true;
  }
}

static bool familyDiscard(void *, const int16_t *, size_t) { return true; }

// url의 WAV를 받아 샘플을 wr에 넘긴다.
// 주소의 "https://호스트/"가 CLOUD_URL과 같은지 (진단용)
static bool familySameHost(const String &url) {
  const char *c = CLOUD_URL;
  const char *s = strstr(c, "://");
  if (!s) return false;
  const char *e = strchr(s + 3, '/');
  size_t n = e ? (size_t)(e - c + 1) : strlen(c);
  return url.length() >= n && strncmp(url.c_str(), c, n) == 0;
}

static int familyFetch(const String &url, WavWrite wr, void *wctx, uint32_t &samples, uint16_t &peak) {
  int result = FAMILY_ERR_HTTP;
  samples = 0;
  peak = 0;
  familyLastSameHost = familySameHost(url);
  familyLastMaxAlloc = ESP.getMaxAllocHeap();
  familyLastHeap = ESP.getFreeHeap();
  familyLastTls = 0;
  NetworkClientSecure secure;  // http보다 오래 살아야 하므로 먼저 만든다
  HTTPClient http;
  http.setReuse(false);  // end()에서 TLS를 바로 닫는다. 기본값(재사용)이면 연결이 남아 다음 TLS를 열 메모리가 모자란다
  secure.setCACert(CLOUD_CA);
  secure.setHandshakeTimeout(10);
  http.setConnectTimeout(8000);
  http.setTimeout(10000);
  http.useHTTP10(true);  // 조각 전송(chunked)을 받지 않게 한다
  if (http.begin(secure, url)) {
    familyLastHttp = http.GET();
    if (familyLastHttp == 200) result = wavCopy(familyStreamRead, http.getStreamPtr(), wr, wctx, samples, peak);
    if (familyLastHttp < 0) {
      char why[2];
      familyLastTls = secure.lastError(why, sizeof why);
    }
    http.end();
  } else {
    familyLastHttp = -100;  // 주소를 읽지 못함
  }
  return result;
}

// 받기에 실패했다. 다음 시도까지 기다림을 늘린다 (형식이 틀린 음성은 familyBadVersion이 따로 막는다).
static int familyFailed(int r) {
  familyRetryGap = familyRetryGap == 0 ? FAMILY_RETRY_MIN_MS
                   : (familyRetryGap >= FAMILY_RETRY_MAX_MS / 2 ? FAMILY_RETRY_MAX_MS : familyRetryGap * 2);
  familyRetryFrom = millis();
  return r;
}

// 다음 시도까지 몇 초 남았는지 (진단용, 0이면 바로)
static uint32_t familyRetryInS() {
  if (familyRetryGap == 0) return 0;
  uint32_t gone = millis() - familyRetryFrom;
  return gone >= familyRetryGap ? 0 : (familyRetryGap - gone) / 1000;
}

// 받아서 /voice.pcm에 쓴다. 검사 때보다 샘플이 적으면 받다가 끊긴 것으로 본다.
static int familyDownload(const String &url, uint32_t checked, uint16_t &peak) {
  File f = LittleFS.open(FAMILY_PATH, "w");
  if (!f) return FAMILY_ERR_FS;
  uint32_t samples;
  int result = familyFetch(url, familyFileWrite, &f, samples, peak);
  if (result == FAMILY_UPDATED && samples < checked) result = FAMILY_ERR_HTTP;
  f.close();
  if (result != FAMILY_UPDATED) LittleFS.remove(FAMILY_PATH);
  return result;
}

// 응답의 voice를 처리한다 (보내기 태스크에서). hasUrl=false면 url이 null이다.
int familyApply(uint32_t version, bool hasUrl, const String &url) {
  if (familyForgotten) return FAMILY_NONE;
  if (hasUrl && version == familyBadVersion) return FAMILY_NONE;
  if (version != familyRetryVersion) {  // 새 번호는 바로 받는다
    familyRetryVersion = version;
    familyRetryGap = 0;
  }
  if (familyRetryGap != 0 && millis() - familyRetryFrom < familyRetryGap) return FAMILY_NONE;
  if (!familyFsReady) return familyFailed(FAMILY_ERR_FS);
  // 먼저 저장하지 않고 한 번 받아 형식·길이·크기를 본다. 쓸 수 없는 음성(무음 녹음 등)이면 옛 음성을 그대로 둔다.
  // 옛 음성은 이 검사 동안에도 재생할 수 있다.
  uint32_t checked = 0;
  if (hasUrl) {
    uint16_t checkPeak;
    int c = familyFetch(url, familyDiscard, nullptr, checked, checkPeak);
    if (c != FAMILY_UPDATED) {
      if (c == FAMILY_ERR_FORMAT || c == FAMILY_ERR_SHORT) {
        familyBadVersion = version;
        return c;
      }
      return familyFailed(c);  // 내려받기 실패면 옛 음성과 번호를 두고 기다렸다가 다시 받는다
    }
  }
  familyReady = false;  // 새로 재생을 시작하지 않게 막고, 재생 중이면 끝날 때까지 기다린다
  for (int i = 0; i < 300 && familyInUse; i++) vTaskDelay(pdMS_TO_TICKS(100));
  if (familyInUse) {
    familyReady = familyVersion != 0;
    return familyFailed(FAMILY_ERR_BUSY);  // 기다렸다가 다시
  }
  LittleFS.remove(FAMILY_PATH);
  familyVersion = 0;
  familySave(0, 0);
  if (!hasUrl) return FAMILY_CLEARED;
  uint16_t peak = 0;
  int r = familyDownload(url, checked, peak);
  if (r != FAMILY_UPDATED) {
    if (r == FAMILY_ERR_FORMAT || r == FAMILY_ERR_SHORT) {
      familyBadVersion = version;
      return r;
    }
    return familyFailed(r);
  }
  if (familyForgotten) {  // 받는 사이 넘겨주기 초기화가 시작됐다
    LittleFS.remove(FAMILY_PATH);
    return FAMILY_NONE;
  }
  familySave(version, peak);
  familyPeak = peak;
  familyVersion = version;
  familyReady = true;
  familyRetryGap = 0;
  return FAMILY_UPDATED;
}
#endif

// 제로 조작 안부등 펌웨어. 배선은 hardware/배선.md를 따른다.
//
// 기본은 실제 모드(판정값 8시간·5분·30분, 시각으로 야간 22~07시). 시험할 때만 컴파일 옵션 -DANBU_TEST_MODE=1.
// 생활 시간 (H14, life_settings.h): 주무시는 시간·확인 시작·외출·부재를 서버 응답으로 받아 위 8시간·야간 대신 쓴다.
//
// 알림 음성 (H3, 약속 I2 docs/기기_통신/02_응답.md 3절)
//   비상·무응답 기록을 남기면 "보호자에게 알리는 중이에요. 잠시만 기다려 주세요" → 서버 응답의 notified가 true면 "알림을 보냈어요".
//   notified가 false(가구 미등록·보호자 없음)이거나 30초 안에 응답이 없으면 "알림을 보내지 못했어요. 급하시면 119에 전화하세요".
//   그 뒤에라도 true가 오면 "알림을 보냈어요". 기록은 성공할 때까지 계속 다시 보낸다.
// 알림 종료 (H4, 같은 문서 4절): 보호자·담당자가 알림을 닫으면 서버가 alert_closed 명령을 주고, 기기는 알림 상태를 푼다.
// 가족 음성 (H9, family_voice.h): 보호자가 앱에서 녹음한 음성을 서버에서 받아 무동작 확인 질문에 쓴다. 없으면 내장 음성.
// 음성 바로 보내기 (H13, voice_push.h): 보호자가 보낸 음성을 롱 폴링으로 받자마자 "띵동" 뒤 받으면서 튼다.
//   재생 중이나 끝난 뒤 30초 안에 버튼을 짧게 누르면 보호자 앱에 "들으셨어요"가 뜬다.
//
// 링 표시
//   파랑(약)      PIR 예열
//   초록(약)      정상. 야간에는 꺼짐
//   초록(밝게)    버튼 확인 직후
//   노랑          무동작 확인 요청, 고온·저온
//   빨강          무응답 또는 비상 (알림 상태)
//   보라          Wi-Fi 설정 모드: 임시 Wi-Fi "AnbuLight-<기기 ID>"에 휴대폰으로 접속해 집 Wi-Fi를 넣는다 (wifi_setup.h)
//   하양(약)      서버가 기기를 거절함 (401·403·404: 토큰·기기 등록 확인). 야간에는 꺼짐
//   하양(차오름)  넘겨주기 초기화 누르는 중 (4번째부터 센 만큼). 다 차면 하양 세 번 깜빡이고 다시 켜진다
//   (연결 끊김 표시는 서버 연동 때 추가)
//
// 버튼: 짧게 = "괜찮아요", 3초 길게 = 비상. 비상은 기기에서 취소할 수 없다. 외출·부재 중에도 비상은 그대로다.
//   넘겨주기 초기화: 켠 뒤 1분 안에 짧게 10번 이어서 누르면 집 Wi-Fi·가족 음성을 지우고 다시 켠다 (아래 "넘겨주기 초기화").
//
// 시리얼 출력 (115200): event=<이름> ... uptime_s=..
// 시리얼 명령 (한 글자 + Enter). s는 늘, 나머지는 TEST_MODE일 때만
//   s 현재 상태
//   i 무동작 확인 바로 시작   h 더움 흉내   c 추움 흉내   x 흉내 해제
//   n 야간 전환               r 보호자 확인(알림 종료, alert_closed 값 0)
//   a 음량 점검: 링을 켠 채 확인 음성을 6000 / 10000 / 14000 / 20000 크기로 차례로 (약 16초)
//   w Wi-Fi 설정 모드 열기 (저장된 값은 새 값이 연결될 때까지 그대로)
//   v 가족 음성 재생 경로 시험: 내장 "확인됐어요" 음성을 가족 음성 파일로 써 둔다 (재부팅하면 안 씀). 그 뒤 i로 확인 질문
//   f 넘겨주기 초기화 바로 실행 (저장한 집 Wi-Fi가 지워져 앱이나 설정 페이지로 다시 넣어야 한다)
//   l 외출·부재 2분 흉내 (다시 누르면 끝냄. 다음 서버 응답이 오면 서버 값으로 돌아감)
//   p <주소> 그 WAV(16 kHz 모노)를 음성 바로 보내기처럼 받으면서 튼다. 같은 Wi-Fi의 http 주소도 된다 (서버에 알리지 않음)
//   q <주소> 음성 바로 보내기 롱 폴링 주소를 바꾼다 (같은 Wi-Fi의 http 주소로 롱 폴링·물러나기 시험. 재부팅하면 원래대로)
#include <ESP_I2S.h>
#include <Wire.h>
#include "uplink.h"
#include "voice.h"
#include "wifi_setup.h"
#include "voice_push.h"

// 시험 모드: 대기 시간이 몇 초로 줄고 시험 명령을 받는다. 시범 운영 기기는 반드시 0 (H5).
// 시험할 때는 컴파일 옵션으로 켠다: --build-property "compiler.cpp.extra_flags=-DANBU_TEST_MODE=1 ..."
#ifndef ANBU_TEST_MODE
#define ANBU_TEST_MODE 0
#endif
const bool TEST_MODE = ANBU_TEST_MODE;

const int PIN_PIR = 27;
const int PIN_BUTTON = 32;
const int PIN_SDA = 21;
const int PIN_SCL = 22;
const int PIN_RING = 18;
const int PIN_BCLK = 26;
const int PIN_LRC = 25;
const int PIN_DIN = 33;

// 판정값은 설계 초안(software/설계.md)의 임시값이다. 인터뷰와 시범 운영으로 바꾼다.
const uint32_t IDLE_LIMIT_MS = 30000UL;  // 시험 모드. 실제 모드는 생활 시간의 확인 시작(life_settings.h, 기본 8시간)
const uint32_t ASK_INTERVAL_MS = TEST_MODE ? 15000UL : 5UL * 60 * 1000;
const int ASK_COUNT = 3;  // 마지막 질문 후 한 번 더 기다리고 무응답 처리
const uint32_t TEMP_HOLD_MS = TEST_MODE ? 10000UL : 30UL * 60 * 1000;
const float TEMP_HIGH_C = 33.0f;
const float TEMP_LOW_C = 15.0f;
const float TEMP_MARGIN_C = 0.5f;  // 경계에서 켜졌다 꺼졌다 하지 않게

const uint32_t PIR_WARMUP_MS = 60000;
const uint32_t ENV_PERIOD_MS = TEST_MODE ? 5000UL : 60000UL;
const uint32_t ENV_RECORD_MS = 60000;  // 원본 기록에는 온습도를 1분마다 남긴다
const uint32_t LONG_PRESS_MS = 3000;
const uint32_t DEBOUNCE_MS = 30;
const uint32_t RELEASE_MS = 200;  // 길게 누르는 중 접촉이 잠깐 끊겨도 뗀 것으로 보지 않는다 (2026.12.03 진단)
const uint32_t OK_LIGHT_MS = 3000;
// 넘겨주기 초기화: 켠 뒤 1분 안에 버튼을 짧게 10번 이어서 누른다 (뗀 뒤 다음 누름까지 1.5초 안)
const uint32_t HANDOVER_WINDOW_MS = 60000;
const int HANDOVER_PRESSES = 10;
const uint32_t HANDOVER_GAP_MS = 1500;
const int HANDOVER_SHOW_FROM = 4;  // 이만큼 누르면 링에 센 수를 보여 준다. 평소 "괜찮아요" 한두 번에는 안 보인다

const int LED_COUNT = 16;
const uint8_t BRIGHT = 60;  // 255의 약 24%. 30%(76)를 넘기지 않는다.
const uint8_t DIM = 10;
const int SAMPLE_RATE = 16000;  // voice.h와 같아야 한다
const int VOICE_PEAK = 20000;   // 최대 32767. 팀장 확인으로 20000 (2026.12.18, 음량 점검 a에서 링 켠 채 brownout 0회)

enum State { NORMAL, CHECKING, ALERT_NO_RESPONSE, ALERT_EMERGENCY };
enum TempState { TEMP_OK, TEMP_HOT, TEMP_COLD };

rmt_data_t symbols[LED_COUNT * 24];
I2SClass i2s;
bool ringReady = false;
bool audioOn = false;  // I2S 클럭이 도는 중. 말하지 않을 때는 꺼서 앰프를 쉬게 한다 (대기 잡음 방지)
uint8_t shtAddress = 0;

State state = NORMAL;
TempState tempState = TEMP_OK;
TempState tempPending = TEMP_OK;
uint32_t tempPendingAt = 0;
float simulatedTemp = NAN;

bool pirReady = false;
bool night = false;  // 시험 모드에서는 명령으로만 바꾼다
int motionState = LOW;
uint32_t lastActivityAt = 0;
uint32_t askAt = 0;
int asked = 0;
uint32_t okLightUntil = 0;

// 알림 전달 상태 (H3·H4)
enum NotifyState { NOTIFY_NONE, NOTIFY_WAIT, NOTIFY_SENT, NOTIFY_FAILED };
const uint32_t NOTIFY_WAIT_MS = 30000;  // 이 안에 서버 답이 없으면 못 보냈다고 안내한다
NotifyState notifyState = NOTIFY_NONE;
uint32_t notifyWaitSince = 0;
uint32_t alertSeq = 0;  // 마지막으로 남긴 emergency·check_no_response 기록의 seq

const int16_t *voiceData = nullptr;
size_t voiceLeft = 0;
size_t tailLeft = 0;  // 음성 뒤 무음. 출력 버퍼에 남은 소리를 비운다.

uint32_t logEvent(const char *name, int value = 0) {
  uint32_t seq = uplinkPush(REC_EVENT, value, name);
  Serial.printf("event=%s uptime_s=%lu\n", name, (unsigned long)(millis() / 1000));
  return seq;
}

// ---- LED 링 (SKC6812, GRB 24비트) ----
// 앞의 lit칸만 켜고 나머지는 끈다
void ringShow(int lit, uint8_t r, uint8_t g, uint8_t b) {
  if (!ringReady) return;
  uint32_t on = ((uint32_t)g << 16) | ((uint32_t)r << 8) | b;
  int n = 0;
  for (int i = 0; i < LED_COUNT; i++) {
    uint32_t grb = i < lit ? on : 0;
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
  delayMicroseconds(300);
}

void ringFill(uint8_t r, uint8_t g, uint8_t b) { ringShow(LED_COUNT, r, g, b); }

// 우선순위: 알림 > 확인 요청 > 버튼 확인 > Wi-Fi 설정 > 온도 > 예열 > 야간 > 서버 거절 > 정상
void updateRing() {
  if (state == ALERT_EMERGENCY || state == ALERT_NO_RESPONSE) ringFill(BRIGHT, 0, 0);
  else if (state == CHECKING) ringFill(BRIGHT, BRIGHT * 2 / 3, 0);
  else if (okLightUntil != 0) ringFill(0, BRIGHT, 0);
  else if (wifiSetupActive()) ringFill(BRIGHT / 2, 0, BRIGHT / 2);
  else if (tempState != TEMP_OK) ringFill(BRIGHT, BRIGHT * 2 / 3, 0);
  else if (!pirReady) ringFill(0, 0, DIM * 2);
  else if (night) ringFill(0, 0, 0);
  else if (uplinkFault()) ringFill(DIM, DIM, DIM);
  else ringFill(0, DIM, 0);
}

// ---- 음성: 조금씩 나눠 보내 버튼이 계속 반응하게 한다 ----
bool audioStart() {
  if (audioOn) return true;
  i2s.setPins(PIN_BCLK, PIN_LRC, PIN_DIN);
  audioOn = i2s.begin(I2S_MODE_STD, SAMPLE_RATE, I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_STEREO);
  if (!audioOn) Serial.println("event=error part=audio");
  return audioOn;
}

void audioStop() {
  i2s.end();
  audioOn = false;
  for (int pin : {PIN_BCLK, PIN_LRC, PIN_DIN}) {  // 떠 있는 선이 잡음을 만들지 않게 LOW로 둔다
    pinMode(pin, OUTPUT);
    digitalWrite(pin, LOW);
  }
}

// ---- 가족 음성 재생 (LittleFS /voice.pcm, family_voice.h) ----
File familyFile;
bool familyPlaying = false;

void stopFamily() {
  if (!familyPlaying) return;
  familyFile.close();
  familyPlaying = false;
  familyInUse = false;
}

bool sayFamily() {
  if (!familyReady) return false;
  familyInUse = true;  // 보내기 태스크가 이 파일을 지우지 않게 먼저 표시한다
  if (!familyReady) {  // 그 사이 새 음성을 받기 시작했다
    familyInUse = false;
    return false;
  }
  familyFile = LittleFS.open(FAMILY_PATH, "r");
  if (!familyFile || familyFile.size() < 2 || !audioStart()) {
    if (familyFile) familyFile.close();
    familyInUse = false;
    return false;
  }
  voiceData = nullptr;
  voiceLeft = 0;
  tailLeft = SAMPLE_RATE / 5;
  familyPlaying = true;
  return true;
}

// 음성 바로 보내기 (voice_push.h): 고리 버퍼에서 꺼내 튼다. 앱이 최대 크기를 0.9 FS로 맞춰 보내므로 내장 음성과 같은 비율로 줄인다
bool pushPrimed = false;
void pumpPush() {
  static int16_t block[256 * 2];
  if (!pushPrimed) {  // 0.3초 모일 때까지 기다린다 (받기가 끝났으면 바로)
    if (pushRingCount() < PUSH_PREBUFFER && !pushEnded) return;
    pushPrimed = true;
  }
  int frames = 0;
  int16_t s;
  while (frames < 256 && pushRingPop(s)) {
    int16_t v = (int16_t)((int32_t)s * VOICE_PEAK / 32767);
    block[frames * 2] = block[frames * 2 + 1] = v;
    frames++;
  }
  if (frames == 0) {
    if (pushEnded) {  // 다 틀었다. 뒤의 무음은 평소 경로로 보낸다
      pushPlaying = false;
      pushFinished = true;
      pushHeardUntil = millis() + PUSH_HEARD_MS;
      tailLeft = SAMPLE_RATE / 5;
      Serial.println("push played");
      return;
    }
    memset(block, 0, 64 * 4);  // 망이 느려 비었다. 잠깐 무음을 넣고 이어서 튼다
    i2s.write((const uint8_t *)block, 64 * 4);
    return;
  }
  i2s.write((const uint8_t *)block, frames * 4);
}

// 무동작 확인 질문: 가족 음성이 있으면 그것, 없으면 내장 음성
void sayCheck() {
  if (!sayFamily()) say(VOICE_CHECK, VOICE_CHECK_LEN);
}

void say(const int16_t *data, size_t length) {
  stopFamily();
  if (!audioStart()) return;
  voiceData = data;
  voiceLeft = length;
  tailLeft = SAMPLE_RATE / 5;
}

void pumpAudio() {
  if (!audioOn) return;
  if (pushPlaying) {
    pumpPush();
    return;
  }
  if (!familyPlaying && voiceLeft == 0 && tailLeft == 0) {  // 끝의 무음까지 보냈으면 클럭을 멈춘다
    audioStop();
    return;
  }
  static int16_t block[256 * 2];
  int frames = 0;
  if (familyPlaying) {
    static int16_t in[256];
    int got = familyFile.read((uint8_t *)in, sizeof(in)) / 2;
    // 녹음 크기를 내장 음성과 맞춘다. 작게 녹음돼도 8배까지만 키운다 (잡음이 커지지 않게)
    int32_t den = familyPeak > VOICE_PEAK / 8 ? familyPeak : VOICE_PEAK / 8;
    for (int i = 0; i < got; i++) {
      int32_t v = (int32_t)in[i] * VOICE_PEAK / den;
      if (v > 32767) v = 32767;
      if (v < -32768) v = -32768;
      block[frames * 2] = block[frames * 2 + 1] = (int16_t)v;
      frames++;
    }
    if (got < 256) stopFamily();  // 끝났으면 다음부터 뒤의 무음을 보낸다
    if (frames > 0) i2s.write((const uint8_t *)block, frames * 4);
    return;
  }
  while (frames < 256 && (voiceLeft > 0 || tailLeft > 0)) {
    int16_t v = 0;
    if (voiceLeft > 0) {
      v = (int16_t)((int32_t)*voiceData++ * VOICE_PEAK / 32767);
      voiceLeft--;
    } else {
      tailLeft--;
    }
    block[frames * 2] = block[frames * 2 + 1] = v;
    frames++;
  }
  i2s.write((const uint8_t *)block, frames * 4);
}

// ---- 알림 전달 (H3) ----
// 비상·무응답 기록을 남기고, 서버 답을 기다리는 동안 "알리는 중이에요"라고 말한다. ("보내고 있어요"는 "보냈어요"와 헷갈렸다, 12.24 1호기)
void raiseAlert(State next, const char *eventName) {
  state = next;
  okLightUntil = 0;
  alertSeq = logEvent(eventName);
  uplinkSendSoon();
  notifyState = NOTIFY_WAIT;
  notifyWaitSince = millis();
  say(VOICE_SENDING, VOICE_SENDING_LEN);
  updateRing();
}

void sayNotifyState() {
  if (notifyState == NOTIFY_SENT) say(VOICE_ALERT, VOICE_ALERT_LEN);
  else if (notifyState == NOTIFY_FAILED) say(VOICE_FAIL, VOICE_FAIL_LEN);
  else say(VOICE_SENDING, VOICE_SENDING_LEN);
}

bool inAlert() { return state == ALERT_EMERGENCY || state == ALERT_NO_RESPONSE; }

void leaveAlert() {
  state = NORMAL;
  notifyState = NOTIFY_NONE;
  lastActivityAt = millis();
}

// 서버 응답에서 온 것을 처리한다 (uplink.h가 넘김)
void checkServer() {
  UplinkNote n;
  while (uplinkTakeNote(n)) {
    if (n.kind == NOTE_ALERT) {
      if (!inAlert() || n.seq != alertSeq) continue;  // 온도 알림이나 지난 알림의 결과
      Serial.printf("server alert seq=%lu notified=%d\n", (unsigned long)n.seq, n.notified ? 1 : 0);
      if (n.notified && notifyState != NOTIFY_SENT) {
        notifyState = NOTIFY_SENT;
        say(VOICE_ALERT, VOICE_ALERT_LEN);
      } else if (!n.notified && notifyState == NOTIFY_WAIT) {
        notifyState = NOTIFY_FAILED;
        say(VOICE_FAIL, VOICE_FAIL_LEN);
      }
    } else if (n.kind == NOTE_VOICE) {
      // 1 새 음성, 2 내장 음성으로 돌아감, 음수는 실패 (family_voice.h FamilyResult). 주소는 찍지 않는다
      Serial.printf("voice result=%d version=%lu http=%d tls=%d same_host=%d heap=%lu max_alloc=%lu retry_in_s=%lu\n", n.code,
                    (unsigned long)n.seq, familyLastHttp, familyLastTls, familyLastSameHost ? 1 : 0,
                    (unsigned long)familyLastHeap, (unsigned long)familyLastMaxAlloc, (unsigned long)familyRetryInS());
      if (n.code == FAMILY_UPDATED) logEvent("voice_updated", 1);
      else if (n.code == FAMILY_CLEARED) logEvent("voice_updated", 0);
      else logEvent("voice_error", -n.code);
    } else if (n.kind == NOTE_CLOSE) {
      // 서버의 seq가 마지막 알림 기록보다 작으면 그 뒤에 새 비상이 있었다는 뜻이라 풀지 않는다 (I2 4절)
      if (!inAlert() || n.seq < alertSeq) {
        Serial.printf("server close ignored seq=%lu last=%lu\n", (unsigned long)n.seq, (unsigned long)alertSeq);
        continue;
      }
      leaveAlert();
      logEvent("alert_closed", 1);  // 1 = 서버 명령
      updateRing();
    }
  }
  if (notifyState == NOTIFY_WAIT && millis() - notifyWaitSince >= NOTIFY_WAIT_MS) {
    notifyState = NOTIFY_FAILED;
    Serial.println("server alert timeout");
    say(VOICE_FAIL, VOICE_FAIL_LEN);
  }
}

// ---- 상태 전환 ----
void startCheck() {
  state = CHECKING;
  asked = 1;
  askAt = millis();
  okLightUntil = 0;
  logEvent("check_started");
  logEvent("check_ask", 1);
  sayCheck();
  updateRing();
}

void updateCheck() {
  if (state != CHECKING || millis() - askAt < ASK_INTERVAL_MS) return;
  askAt = millis();
  if (asked < ASK_COUNT) {
    logEvent("check_ask", ++asked);
    sayCheck();
  } else {
    raiseAlert(ALERT_NO_RESPONSE, "check_no_response");
  }
}

void shortPress() {
  if (pushPlaying || (pushHeardUntil != 0 && (int32_t)(millis() - pushHeardUntil) < 0)) pushHeard = true;  // 보낸 음성을 들으셨다
  if (state == ALERT_EMERGENCY) {  // 당황해서 다시 눌러 취소되는 일을 막는다. 지금 전달 상태를 다시 말한다
    logEvent("button_ignored_emergency");
    sayNotifyState();
    return;
  }
  if (state == CHECKING) logEvent("check_ok");
  else if (state == ALERT_NO_RESPONSE) logEvent("check_ok_late");
  else logEvent("button");
  leaveAlert();
  okLightUntil = millis() + OK_LIGHT_MS;
  say(VOICE_OK, VOICE_OK_LEN);
  updateRing();
}

void emergency() { raiseAlert(ALERT_EMERGENCY, "emergency"); }

// ---- 넘겨주기 초기화 ----
// 기기를 다른 집에 줄 때 쓴다. 펌웨어는 그대로 두고, 기기에 남은 이 집의 값(집 Wi-Fi, 가족 음성, 보내지 못한 기록)을 지운 뒤 다시 켠다.
// 다시 켜지면 쓸 Wi-Fi가 없어 설정 모드(보라)로 들어가고, 새 보호자가 앱에서 처음부터 설정한다.
// 서버의 가구 연결과 기록은 그대로다. 운영자가 따로 뗀다 (hardware/README.md "기기 넘겨주기").
// 켠 뒤 1분 안에만 받는다. 그 안에 3초 길게 누르면(비상) 이번 부팅에서는 더 받지 않고, 비상·무응답 알림 중에도 받지 않는다.
// 누를 때마다 평소처럼 "괜찮아요"로도 처리한다 (확인 질문 중이면 응답이 된다).
bool handoverBlocked = false;
int handoverCount = 0;
uint32_t handoverLastAt = 0;

void handoverReset() {
  Serial.println("event=handover_reset");
  stopFamily();
  voiceLeft = 0;
  tailLeft = 0;
  if (audioOn) audioStop();
  familyForget();
  wifiForget();
  lifeForget();
  for (int i = 0; i < 3; i++) {  // 하양 세 번 깜빡임
    ringFill(BRIGHT, BRIGHT, BRIGHT);
    delay(300);
    ringFill(0, 0, 0);
    delay(300);
  }
  familyForget();  // 깜빡이는 사이 보내기 태스크가 음성을 썼으면 다시 지운다
  Serial.println("handover done restarting");
  Serial.flush();
  ESP.restart();  // RAM에 있던 보내지 못한 기록도 여기서 사라진다
}

void countHandoverPress() {
  if (handoverBlocked || inAlert() || millis() >= HANDOVER_WINDOW_MS) {
    handoverCount = 0;
    return;
  }
  if (handoverCount > 0 && millis() - handoverLastAt > HANDOVER_GAP_MS) handoverCount = 0;
  handoverCount++;
  handoverLastAt = millis();
  if (handoverCount >= HANDOVER_PRESSES) handoverReset();
  else if (handoverCount >= HANDOVER_SHOW_FROM) ringShow(handoverCount * LED_COUNT / HANDOVER_PRESSES, BRIGHT, BRIGHT, BRIGHT);
}

// ---- 입력 ----
void checkButton() {
  static int stable = HIGH;
  static int raw = HIGH;
  static uint32_t changedAt = 0;
  static uint32_t pressedAt = 0;
  static bool longDone = false;
  int now = digitalRead(PIN_BUTTON);
  if (now != raw) {
    raw = now;
    changedAt = millis();
  }
  if (raw != stable && millis() - changedAt >= (raw == HIGH ? RELEASE_MS : DEBOUNCE_MS)) {
    stable = raw;
    uplinkPush(REC_BUTTON, stable == LOW ? 1 : 0);
    if (stable == LOW) {
      pressedAt = millis();
      longDone = false;
    } else if (!longDone) {
      shortPress();
      countHandoverPress();
    }
  }
  if (stable == LOW && !longDone && millis() - pressedAt >= LONG_PRESS_MS) {
    longDone = true;
    handoverBlocked = true;
    emergency();
  }
}

void checkPir() {
  if (!pirReady) {
    if (millis() < PIR_WARMUP_MS) return;
    pirReady = true;
    lastActivityAt = millis();
    logEvent("pir_ready");
    updateRing();
  }
  int now = digitalRead(PIN_PIR);
  if (now != motionState) {
    motionState = now;
    uplinkPush(REC_MOTION, now == HIGH ? 1 : 0);
    Serial.printf("event=motion state=%d uptime_s=%lu\n", now == HIGH ? 1 : 0, (unsigned long)(millis() / 1000));
  }
  if (motionState == HIGH) lastActivityAt = millis();
}

uint32_t idleLimitMs() { return TEST_MODE ? IDLE_LIMIT_MS : (uint32_t)lifeIdleMin * 60000UL; }

void checkIdle() {
  static bool wasAway = false;
  if (lifeAway()) {  // 외출·부재 중에는 확인하지 않는다 (생활 시간, H14)
    if (!wasAway) {
      wasAway = true;
      logEvent("away", 1);
    }
    return;
  }
  if (wasAway) {  // 돌아오셨다. 비운 동안을 무동작으로 세지 않는다
    wasAway = false;
    lastActivityAt = millis();
    logEvent("away", 0);
  }
  if (!pirReady || night || state != NORMAL) return;
  if (millis() - lastActivityAt >= idleLimitMs()) startCheck();
}

// ---- 온습도 ----
uint8_t crc8(const uint8_t *data) {
  uint8_t crc = 0xFF;
  for (int i = 0; i < 2; i++) {
    crc ^= data[i];
    for (int b = 0; b < 8; b++) crc = (crc & 0x80) ? (crc << 1) ^ 0x31 : crc << 1;
  }
  return crc;
}

bool findSensor() {
  for (uint8_t a : {0x44, 0x45}) {
    Wire.beginTransmission(a);
    if (Wire.endTransmission() == 0) {
      shtAddress = a;
      return true;
    }
  }
  return false;
}

bool readSensor(float &temperature, float &humidity) {
  if (shtAddress == 0 && !findSensor()) return false;
  Wire.beginTransmission(shtAddress);
  Wire.write(0x24);
  Wire.write(0x00);
  if (Wire.endTransmission() != 0) return false;
  delay(20);
  if (Wire.requestFrom(shtAddress, (uint8_t)6) != 6) return false;
  uint8_t d[6];
  for (int i = 0; i < 6; i++) d[i] = Wire.read();
  if (crc8(d) != d[2] || crc8(d + 3) != d[5]) return false;
  temperature = -45.0f + 175.0f * ((d[0] << 8) | d[1]) / 65535.0f;
  humidity = 100.0f * ((d[3] << 8) | d[4]) / 65535.0f;
  return true;
}

void judgeTemp(float t) {
  TempState target = tempState;
  if (t >= TEMP_HIGH_C) target = TEMP_HOT;
  else if (t <= TEMP_LOW_C) target = TEMP_COLD;
  else if (t < TEMP_HIGH_C - TEMP_MARGIN_C && t > TEMP_LOW_C + TEMP_MARGIN_C) target = TEMP_OK;

  // 부팅 뒤 첫 판정은 정상이어도 남긴다. 그래야 이전 부팅의 온도 알림이 서버에서 닫힌다 (I2 8절 4번).
  static bool firstJudged = false;
  if (!firstJudged) {
    firstJudged = true;
    if (target == TEMP_OK) logEvent("temp_normal");
  }
  if (target == tempState) {
    tempPending = tempState;
    return;
  }
  if (target != tempPending) {
    tempPending = target;
    tempPendingAt = millis();
  }
  // 위험 온도는 일정 시간 이어져야 알리고, 정상 복귀는 바로 반영한다.
  if (target != TEMP_OK && millis() - tempPendingAt < TEMP_HOLD_MS) return;
  tempState = target;
  if (target == TEMP_HOT) logEvent("temp_high");
  else if (target == TEMP_COLD) logEvent("temp_low");
  else logEvent("temp_normal");
  // 확인 요청이나 알림 중에는 그 음성을 덮지 않는다.
  if (state == NORMAL) {
    if (target == TEMP_HOT) say(VOICE_HOT, VOICE_HOT_LEN);
    if (target == TEMP_COLD) say(VOICE_COLD, VOICE_COLD_LEN);
  }
  updateRing();
}

void checkEnv() {
  static uint32_t lastAt = 0;
  if (lastAt != 0 && millis() - lastAt < ENV_PERIOD_MS) return;
  lastAt = millis();
  float t, h;
  if (!readSensor(t, h)) {
    shtAddress = 0;
    logEvent("sht31_error");
    return;
  }
  bool simulated = !isnan(simulatedTemp);
  if (simulated) t = simulatedTemp;
  static uint32_t recordedAt = 0;
  if (recordedAt == 0 || millis() - recordedAt >= ENV_RECORD_MS) {
    recordedAt = millis();
    uplinkPush(REC_ENV, simulated ? 1 : 0, nullptr, t, h);
  }
  Serial.printf("event=env temp_c=%.1f humidity=%.1f simulated=%d\n", t, h, simulated ? 1 : 0);
  judgeTemp(t);
}

// 실제 모드에서는 맞춰진 시각으로 야간(22~07시)을 정한다.
void checkNight() {
  if (TEST_MODE || !clockReady()) return;
  time_t now = time(nullptr);
  tm local;
  localtime_r(&now, &local);
  bool isNight = lifeIsNightAt(local.tm_hour * 60 + local.tm_min);  // 주무시는 시간 (생활 시간, 기본 22~7시)
  if (isNight != night) {
    night = isNight;
    lastActivityAt = millis();
    logEvent("night", night ? 1 : 0);
    updateRing();
  }
}

// ---- Wi-Fi 설정 모드 (wifi_setup.h) ----
void checkWifi() {
  switch (wifiTick()) {
    case WIFI_EV_SETUP_ON:
      logEvent("wifi_setup", wifiSetupReason());  // 1 저장값 없음, 2 시험 명령, 3 켠 뒤 1분 연결 실패
      Serial.printf("wifi setup ap=%s url=http://192.168.4.1\n", wifiSetupName().c_str());
      updateRing();
      break;
    case WIFI_EV_SAVED: logEvent("wifi_saved"); break;
    case WIFI_EV_TRY_FAILED: logEvent("wifi_try_failed", wifiFailReason()); break;  // 값: 끊긴 이유 코드
    case WIFI_EV_SETUP_OFF:
      logEvent("wifi_setup_done");
      updateRing();
      break;
    default: break;
  }
}

// ---- 시험 명령 ----
// ---- 소리 점검 (시험 명령 a): 조건만 바꿔 같은 음성을 차례로 들려준다 ----
void playBlocking(const int16_t *data, size_t length, int peak, int toneHz = 0) {
  if (!audioStart()) return;
  static int16_t block[256 * 2];
  size_t left = length;
  size_t n = 0;
  int tail = SAMPLE_RATE / 5;
  while (left > 0 || tail > 0) {
    int frames = 0;
    while (frames < 256 && (left > 0 || tail > 0)) {
      int16_t v = 0;
      if (left > 0) {
        int32_t raw = toneHz ? (int32_t)(32767 * sinf(2 * PI * toneHz * n++ / SAMPLE_RATE)) : *data++;
        v = (int16_t)(raw * peak / 32767);
        left--;
      } else {
        tail--;
      }
      block[frames * 2] = block[frames * 2 + 1] = v;
      frames++;
    }
    i2s.write((const uint8_t *)block, frames * 4);
  }
  audioStop();
}

void audioTest() {
  voiceLeft = 0;
  tailLeft = 0;
  ringFill(BRIGHT, BRIGHT * 2 / 3, 0);  // 실제 확인 요청 때처럼 링을 켠 채로 (전원 부담이 가장 큼)
  const int peaks[] = {6000, 10000, 14000, 20000};
  for (int i = 0; i < 4; i++) {
    Serial.printf("audiotest step=%d voice peak=%d\n", i + 1, peaks[i]);
    playBlocking(VOICE_CHECK, VOICE_CHECK_LEN, peaks[i]);
    delay(1500);
  }
  updateRing();
  Serial.println("audiotest done");
}

// 시험 명령 v: 내려받기 없이 재생 경로만 시험한다. 번호는 바꾸지 않아 서버에는 영향이 없고, 재부팅하면 쓰지 않는다.
void familyTestFill() {
  if (!familyFsReady || familyInUse) {
    Serial.println("voice test busy");
    return;
  }
  File f = LittleFS.open(FAMILY_PATH, "w");
  bool ok = f && f.write((const uint8_t *)VOICE_OK, VOICE_OK_LEN * 2) == VOICE_OK_LEN * 2;
  if (f) f.close();
  familyPeak = 32000;  // make_voice.py가 32000으로 맞춘다
  familyReady = ok;
  Serial.printf("voice test ready=%d\n", ok ? 1 : 0);
}

void printStatus() {
  Serial.printf("status state=%d temp_state=%d night=%d pir_ready=%d idle_s=%lu wifi=%d setup=%d notify=%d test=%d voice=%lu/%d push=%d life=%02u:%02u-%02u:%02u/%u away=%d heap=%lu max_alloc=%lu\n",
                state, tempState, night ? 1 : 0, pirReady ? 1 : 0, (unsigned long)((millis() - lastActivityAt) / 1000),
                WiFi.status() == WL_CONNECTED ? 1 : 0, wifiSetupActive() ? 1 : 0, notifyState, TEST_MODE ? 1 : 0,
                (unsigned long)familyVersion, familyReady ? 1 : 0, pushPlaying ? 2 : (pushAllowed ? 1 : 0),
                lifeNightFrom / 60, lifeNightFrom % 60, lifeNightTo / 60, lifeNightTo % 60, lifeIdleMin, lifeAway() ? 1 : 0,
                (unsigned long)ESP.getFreeHeap(), (unsigned long)ESP.getMaxAllocHeap());
}

void checkCommands() {
  if (!Serial.available()) return;
  int c = Serial.read();
  if (c == 's') printStatus();
  if (!TEST_MODE) return;
  switch (c) {
    case 'i':
      if (state == NORMAL) startCheck();
      break;
    case 'h': simulatedTemp = 35.0f; Serial.println("cmd=hot"); break;
    case 'c': simulatedTemp = 12.0f; Serial.println("cmd=cold"); break;
    case 'x': simulatedTemp = NAN; Serial.println("cmd=clear"); break;
    case 'n':
      night = !night;
      lastActivityAt = millis();
      Serial.printf("cmd=night value=%d\n", night ? 1 : 0);
      updateRing();
      break;
    case 'r':
      if (state != NORMAL) {
        leaveAlert();
        logEvent("alert_closed", 0);  // 0 = USB 시험 명령
        updateRing();
      }
      break;
    case 'a': audioTest(); break;
    case 'w': wifiStartSetup(); break;
    case 'v': familyTestFill(); break;
    case 'f': handoverReset(); break;
    case 'l':  // 외출·부재 2분 흉내 (생활 시간). 다시 누르면 끝낸다. 서버 응답이 오면 서버 값으로 돌아간다
      if (clockReady()) {
        uint32_t away = lifeAway() ? 0 : (uint32_t)time(nullptr) + 120;
        lifeApply(lifeNightFrom, lifeNightTo, lifeIdleMin, away);
        Serial.printf("cmd=away value=%d\n", away ? 1 : 0);
      }
      break;
    case 'p': {  // p <http 주소>: 그 WAV를 음성 바로 보내기처럼 받으면서 튼다 (서버에 알리지 않음)
      String u = Serial.readStringUntil('\n');
      u.trim();
      if (u.length() > 0 && u.length() < sizeof(pushTestBuf)) {
        u.toCharArray(pushTestBuf, sizeof(pushTestBuf));
        pushTestReq = true;
        Serial.println("cmd=push_test");
      }
      break;
    }
    case 'q': {  // q <http 주소>: 음성 바로 보내기 폴링 주소를 바꾼다 (Mac에서 롱 폴링·물러나기 시험)
      String u = Serial.readStringUntil('\n');
      u.trim();
      if (u.length() > 0) {
        pushUrl = u;
        Serial.println("cmd=push_url");
      }
      break;
    }
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  pinMode(PIN_PIR, INPUT_PULLDOWN);
  Wire.begin(PIN_SDA, PIN_SCL);
  delay(500);

  ringReady = rmtInit(PIN_RING, RMT_TX_MODE, RMT_MEM_NUM_BLOCKS_1, 10000000);
  if (!ringReady) Serial.println("event=error part=ring");
  ringFill(0, 0, 0);  // 재시작 때 남은 불빛을 끄고, 전류가 적은 상태에서 무선을 켠다
  delay(200);
  wifiBegin();  // 저장된 집 Wi-Fi로 붙거나, 없으면 설정 모드 (wifi_setup.h)
  familyBegin();  // 저장된 가족 음성 (family_voice.h)
  lifeBegin();  // 저장한 생활 시간 (life_settings.h)
  uplinkBegin(TEST_MODE);
  pushBegin();  // 음성 바로 보내기 롱 폴링 (voice_push.h)
  logEvent("boot", TEST_MODE ? 1 : 0);
  delay(1500);

  say(VOICE_OK, 0);  // 시작 점검: 무음만 보내고 클럭을 멈춘다

  updateRing();
}

// ---- 음성 바로 보내기 (voice_push.h) ----
// 띵동: 두 음 (0.15초 + 0.25초)
void playChime() {
  playBlocking(nullptr, SAMPLE_RATE * 15 / 100, 9000, 880);
  playBlocking(nullptr, SAMPLE_RATE * 25 / 100, 9000, 660);
}

void checkPush() {
  if (pushStartReq) {
    pushStartReq = false;
    if (state != NORMAL) {
      pushAbort = true;
    } else {
      Serial.println("push start");
      stopFamily();
      voiceLeft = 0;
      tailLeft = 0;
      playChime();
      pushPrimed = false;
      pushPlaying = audioStart();
      if (!pushPlaying) pushAbort = true;
    }
  }
  if (pushPlaying && state != NORMAL) {  // 알림·확인 질문이 시작됐다. 그쪽 소리가 먼저다
    pushPlaying = false;
    pushAbort = true;
    Serial.println("push aborted");
  }
  if (pushHeardUntil != 0 && (int32_t)(millis() - pushHeardUntil) >= 0) pushHeardUntil = 0;
  // 새 음성을 받아도 되는 때: 평소 상태, 설정 모드 아님, 다른 소리 없음
  pushAllowed = state == NORMAL && !wifiSetupActive() && !audioOn && !pushPlaying && !pushStartReq;
}

void loop() {
  checkButton();
  checkPir();
  checkNight();
  checkIdle();
  updateCheck();
  checkEnv();
  checkCommands();
  checkWifi();
  checkServer();
  static bool faultShown = false;  // 서버 거절 표시는 보내기 태스크가 바꾸므로 여기서 살핀다
  if (uplinkFault() != faultShown) {
    faultShown = uplinkFault();
    logEvent("uplink_fault", faultShown ? 1 : 0);
    updateRing();
  }
  if (okLightUntil != 0 && (int32_t)(millis() - okLightUntil) >= 0) {
    okLightUntil = 0;
    updateRing();
  }
  checkPush();
  pumpAudio();
  delay(1);
}

// 생활 시간 설정 (H14, PRD D23 · 앱 F14 · 대시보드 F15 · 서버 B14, 약속 I2 settings).
//
// 보호자 앱·기관 대시보드에서 정한 가구의 생활 시간을 서버 응답(200)의 settings로 받아 NVS에 두고 쓴다.
//   "settings":{"night_from_min":1320,"night_to_min":420,"idle_limit_min":480,"away_until":null}
//   night_*_min은 한국 시간 0시부터 분, away_until은 유닉스 초 또는 null.
// - 주무시는 시간 (자정을 넘을 수 있음, 3~14시간): 그동안 무동작 확인을 쉬고 링을 끈다. 실제 모드만 (시험 모드는 명령 n).
// - 확인 시작 (240·360·480·720분): 낮에 움직임이 이만큼 없으면 확인 질문. 실제 모드만 (시험 모드는 30초).
// - 외출·부재: away_until 전까지 무동작 확인을 하지 않는다. 비상 버튼·온도 판정·음성 바로 보내기는 그대로.
// 받은 값이 범위를 벗어나면 그 항목은 버리고 지금 값을 쓴다. 서버에 닿기 전에는 저장값, 처음에는 기본값(22:00~07:00, 480분).
// 받기는 보내기 태스크(uplink.h readLife)가, 쓰기는 메인 루프가 한다. 값 하나하나는 16·32비트라 한 번에 읽힌다.
#pragma once
#include <Preferences.h>

const uint16_t LIFE_NIGHT_FROM_DEFAULT = 22 * 60;
const uint16_t LIFE_NIGHT_TO_DEFAULT = 7 * 60;
const uint16_t LIFE_IDLE_DEFAULT = 480;

static volatile uint16_t lifeNightFrom = LIFE_NIGHT_FROM_DEFAULT;
static volatile uint16_t lifeNightTo = LIFE_NIGHT_TO_DEFAULT;
static volatile uint16_t lifeIdleMin = LIFE_IDLE_DEFAULT;
static volatile uint32_t lifeAwayUntil = 0;  // 0 = 집에 계심

static bool lifeValidNight(int64_t from, int64_t to) {
  if (from < 0 || from >= 1440 || to < 0 || to >= 1440 || from % 10 != 0 || to % 10 != 0) return false;
  int len = (int)((to - from + 1440) % 1440);
  return len >= 180 && len <= 840;
}

static bool lifeValidIdle(int64_t m) { return m == 240 || m == 360 || m == 480 || m == 720; }

// setup에서 부른다
void lifeBegin() {
  Preferences p;
  p.begin("life", true);
  uint16_t from = p.getUShort("from", LIFE_NIGHT_FROM_DEFAULT);
  uint16_t to = p.getUShort("to", LIFE_NIGHT_TO_DEFAULT);
  uint16_t idle = p.getUShort("idle", LIFE_IDLE_DEFAULT);
  uint32_t away = p.getUInt("away", 0);
  p.end();
  if (lifeValidNight(from, to)) {
    lifeNightFrom = from;
    lifeNightTo = to;
  }
  if (lifeValidIdle(idle)) lifeIdleMin = idle;
  lifeAwayUntil = away;
}

// 바뀐 값만 저장한다. 바뀌었으면 true
static bool lifeApply(uint16_t from, uint16_t to, uint16_t idle, uint32_t away) {
  if (from == lifeNightFrom && to == lifeNightTo && idle == lifeIdleMin && away == lifeAwayUntil) return false;
  lifeNightFrom = from;
  lifeNightTo = to;
  lifeIdleMin = idle;
  lifeAwayUntil = away;
  Preferences p;
  p.begin("life", false);
  p.putUShort("from", from);
  p.putUShort("to", to);
  p.putUShort("idle", idle);
  p.putUInt("away", away);
  p.end();
  Serial.printf("life night=%02u:%02u-%02u:%02u idle_min=%u away_until=%lu\n", from / 60, from % 60, to / 60, to % 60,
                idle, (unsigned long)away);
  return true;
}

// 넘겨주기 초기화 (anbu_light.ino): 이 집의 생활 시간도 지운다
void lifeForget() {
  Preferences p;
  p.begin("life", false);
  p.clear();
  p.end();
  lifeNightFrom = LIFE_NIGHT_FROM_DEFAULT;
  lifeNightTo = LIFE_NIGHT_TO_DEFAULT;
  lifeIdleMin = LIFE_IDLE_DEFAULT;
  lifeAwayUntil = 0;
}

// 한국 시간 0시부터 분 → 주무시는 시간인지 (자정을 넘는 구간 포함)
bool lifeIsNightAt(int minuteOfDay) {
  uint16_t from = lifeNightFrom, to = lifeNightTo;
  if (from < to) return minuteOfDay >= from && minuteOfDay < to;
  return minuteOfDay >= from || minuteOfDay < to;
}

// 지금 외출·부재 중인지 (시각을 아직 못 맞췄으면 아님)
bool lifeAway() {
  uint32_t until = lifeAwayUntil;
  time_t now = time(nullptr);
  return until != 0 && now > 1700000000 && now < (time_t)until;
}

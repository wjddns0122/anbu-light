// 생활 시간 설정(주무시는 시간, 확인 시작, 외출·부재)의 기본값·검사·표시 (F15).
// 기준은 PRD D23(12.25 팀장 결정)과 서버 B14: 가구마다 한 행, 없으면 기본값.
// 값 검사는 서버 함수 `update_household_settings`와 같게 한다 (서버가 마지막에 다시 본다).
import type { HouseholdSettingsInput, HouseholdSettingsRow, MemberRow } from './db.ts'
import {
  formatDateTime,
  formatHourMinute,
  formatMonthDay,
  kstDayNumber,
  kstDayStart,
  kstWeekday,
} from './format.ts'
import {
  formatDuration,
  formatKstMinute,
  parseKstMinute,
  withSubjectParticle,
} from './household-detail-view.ts'

const MINUTE_MS = 60 * 1000
const HOUR_MIN = 60
const DAY_MIN = 24 * HOUR_MIN

/** 시각은 10분 단위로만 정한다. */
export const SETTINGS_STEP_MIN = 10

/** 주무시는 시간의 길이 (자정을 넘겨도 된다). */
export const NIGHT_MIN_HOURS = 3
export const NIGHT_MAX_HOURS = 14

/** 확인 시작(낮에 움직임이 없으면 몇 분 뒤 여쭤볼지)으로 고를 수 있는 값. */
export const IDLE_LIMIT_OPTIONS = [240, 360, 480, 720] as const

/** 외출·부재는 지금부터 이 날수 안으로만 정한다. */
export const AWAY_MAX_DAYS = 30

/** 기본값 (지금까지의 고정값): 밤 22:00~07:00, 움직임이 없으면 8시간 뒤 확인, 부재 없음. */
export const DEFAULT_NIGHT_FROM_MIN = 22 * HOUR_MIN
export const DEFAULT_NIGHT_TO_MIN = 7 * HOUR_MIN
export const DEFAULT_IDLE_LIMIT_MIN = 480

/** 빠른 선택의 끝 시각: 그날 저녁 18시 (한국 시간). */
export const AWAY_QUICK_END_HOUR = 18

/** 서버에 행이 없을 때의 값 (아무도 바꾸지 않음). */
export function defaultSettings(householdId: string): HouseholdSettingsRow {
  return {
    household_id: householdId,
    night_from: formatClock(DEFAULT_NIGHT_FROM_MIN),
    night_to: formatClock(DEFAULT_NIGHT_TO_MIN),
    idle_limit_min: DEFAULT_IDLE_LIMIT_MIN,
    away_until: null,
    updated_at: null,
    updated_by: null,
  }
}

// ---------------------------------------------------------------------------
// 시각
// ---------------------------------------------------------------------------

/** "22:00" 또는 "22:00:00"을 0시부터의 분으로. 모양이 틀리면 null. */
export function parseClock(text: string): number | null {
  const match = /^([01]\d|2[0-3]):([0-5]\d)(?::[0-5]\d(?:\.\d+)?)?$/.exec(text.trim())
  return match ? Number(match[1]) * HOUR_MIN + Number(match[2]) : null
}

/** 0시부터의 분을 "06:30"으로. */
export function formatClock(minutes: number): string {
  const value = ((minutes % DAY_MIN) + DAY_MIN) % DAY_MIN
  const hours = Math.floor(value / HOUR_MIN)
  return `${String(hours).padStart(2, '0')}:${String(value % HOUR_MIN).padStart(2, '0')}`
}

/** 주무시는 시간의 길이(분). 끝이 시작보다 이르면 자정을 넘긴 것으로 센다. 같으면 0. */
export function nightLengthMin(fromMin: number, toMin: number): number {
  return (((toMin - fromMin) % DAY_MIN) + DAY_MIN) % DAY_MIN
}

// ---------------------------------------------------------------------------
// 값 검사 (서버 함수와 같은 규칙)
// ---------------------------------------------------------------------------

/** 주무시는 시간이 틀렸으면 그 까닭. 맞으면 null. */
export function nightProblem(fromMin: number, toMin: number): string | null {
  const onStep = (value: number) =>
    Number.isInteger(value) && value >= 0 && value < DAY_MIN && value % SETTINGS_STEP_MIN === 0
  if (!onStep(fromMin) || !onStep(toMin)) return '시각은 10분 단위로 골라 주세요.'
  const length = nightLengthMin(fromMin, toMin)
  if (length < NIGHT_MIN_HOURS * HOUR_MIN) {
    return `주무시는 시간은 ${NIGHT_MIN_HOURS}시간 이상이어야 해요. 지금은 ${formatDuration(length)}이에요.`
  }
  if (length > NIGHT_MAX_HOURS * HOUR_MIN) {
    return `주무시는 시간은 ${NIGHT_MAX_HOURS}시간을 넘을 수 없어요. 지금은 ${formatDuration(length)}이에요.`
  }
  return null
}

/** 확인 시작 값이 틀렸으면 그 까닭. */
export function idleProblem(idleLimitMin: number): string | null {
  return (IDLE_LIMIT_OPTIONS as readonly number[]).includes(idleLimitMin)
    ? null
    : '확인 시작은 4·6·8·12시간 가운데 골라 주세요.'
}

/**
 * 확인 시작이 깨어 계신 시간(24시간 - 주무시는 시간) 안에 오는지 (서버 check와 같다).
 * 기기는 일어나시는 때부터 무동작을 다시 세고 밤에는 여쭤보지 않으므로,
 * 둘을 더해 24시간 이상이면 무응답 확인이 시작되지 않는다 (밤 12시간 이상 + 확인 12시간).
 */
export function idleFitsDay(fromMin: number, toMin: number, idleLimitMin: number): boolean {
  return nightLengthMin(fromMin, toMin) + idleLimitMin < DAY_MIN
}

/** 확인 시작이 깨어 계신 시간 안에 오지 않으면 그 까닭. 주무시는 시간이나 확인 시작 자체가 틀리면 null (그 칸의 까닭만 보인다). */
export function idleDayProblem(fromMin: number, toMin: number, idleLimitMin: number): string | null {
  if (nightProblem(fromMin, toMin) !== null || idleProblem(idleLimitMin) !== null) return null
  if (idleFitsDay(fromMin, toMin, idleLimitMin)) return null
  return `주무시는 시간이 ${formatDuration(nightLengthMin(fromMin, toMin))}이라 확인 시작 ${formatDuration(idleLimitMin)}이면 깨어 계신 동안 여쭤보지 못해요. 더 짧게 골라 주세요.`
}

/** 외출·부재 끝 시각이 틀렸으면 그 까닭. null(부재 없음)은 늘 맞다. */
export function awayProblem(awayUntil: Date | null, now: Date): string | null {
  if (awayUntil === null) return null
  if (awayUntil.getTime() <= now.getTime()) {
    return '외출·부재 끝 시각이 이미 지났어요. 앞으로의 시각을 골라 주세요.'
  }
  if (awayUntil.getTime() > now.getTime() + AWAY_MAX_DAYS * DAY_MIN * MINUTE_MS) {
    return `외출·부재는 지금부터 ${AWAY_MAX_DAYS}일 안으로만 정할 수 있어요.`
  }
  return null
}

/** 대화상자에서 고른 값. 시각은 0시부터의 분. */
export type SettingsDraft = {
  nightFromMin: number
  nightToMin: number
  idleLimitMin: number
  awayUntil: Date | null
}

export type SettingsProblems = Partial<Record<'night' | 'idle' | 'away', string>>

export type SettingsCheck = { input: HouseholdSettingsInput } | { problems: SettingsProblems }

/** 고른 값을 검사해 서버 함수에 보낼 값으로 만든다. 틀린 곳이 있으면 칸마다 까닭을 준다. */
export function checkSettings(householdId: string, draft: SettingsDraft, now: Date): SettingsCheck {
  const problems: SettingsProblems = {}
  const night = nightProblem(draft.nightFromMin, draft.nightToMin)
  if (night) problems.night = night
  const idle =
    idleProblem(draft.idleLimitMin) ??
    idleDayProblem(draft.nightFromMin, draft.nightToMin, draft.idleLimitMin)
  if (idle) problems.idle = idle
  const away = awayProblem(draft.awayUntil, now)
  if (away) problems.away = away
  if (Object.keys(problems).length > 0) return { problems }
  return {
    input: {
      householdId,
      nightFrom: formatClock(draft.nightFromMin),
      nightTo: formatClock(draft.nightToMin),
      idleLimitMin: draft.idleLimitMin,
      // 오프셋(Z)을 붙인 ISO 8601로 보낸다 (I3 1절 2번).
      awayUntil: draft.awayUntil ? draft.awayUntil.toISOString() : null,
    },
  }
}

// ---------------------------------------------------------------------------
// 외출·부재 빠른 선택 (보호자 앱 C6과 같은 선택지)
// ---------------------------------------------------------------------------

export type AwayQuick = 'tonight' | 'tomorrow' | 'three_days'

export const AWAY_QUICK_OPTIONS = [
  { value: 'tonight', label: '오늘 저녁까지', days: 0 },
  { value: 'tomorrow', label: '내일까지', days: 1 },
  { value: 'three_days', label: '3일', days: 3 },
] as const satisfies readonly { value: AwayQuick; label: string; days: number }[]

/** 빠른 선택의 끝 시각: 오늘부터 며칠 뒤 저녁 18시(한국 시간). 이미 지났으면 null (오늘 저녁). */
export function quickAwayUntil(option: AwayQuick, now: Date): Date | null {
  const days = AWAY_QUICK_OPTIONS.find((item) => item.value === option)?.days ?? 0
  const at = new Date(
    kstDayStart(kstDayNumber(now) + days).getTime() + AWAY_QUICK_END_HOUR * HOUR_MIN * MINUTE_MS,
  )
  return at.getTime() > now.getTime() ? at : null
}

/** "날짜 고르기"의 처음 값: 지금 정해 둔 끝 시각, 없으면 내일 저녁 18시. */
export function initialCustomAway(current: Date | null, now: Date): string {
  return formatKstMinute(current ?? (quickAwayUntil('tomorrow', now) as Date))
}

/**
 * 외출·부재를 어떻게 골랐는지. keep = 지금 정해 둔 끝 시각 그대로,
 * quick = 빠른 선택, custom = 날짜를 직접 적음, none = 부재 없음(부재 끝내기).
 */
export type AwayChoice =
  | { kind: 'none' }
  | { kind: 'keep' }
  | { kind: 'quick'; option: AwayQuick }
  | { kind: 'custom'; text: string }

export type AwayResolution = { at: Date | null } | { problem: string }

/** 고른 외출·부재를 끝 시각으로 바꾼다. `current`는 지금 정해 둔 끝 시각(없으면 null). */
export function resolveAway(choice: AwayChoice, current: Date | null, now: Date): AwayResolution {
  switch (choice.kind) {
    case 'none':
      return { at: null }
    case 'keep':
      // 창을 연 사이에 끝났으면 부재 없음이다 (서버도 지난 시각은 부재 없음으로 둔다).
      return { at: current !== null && current.getTime() > now.getTime() ? current : null }
    case 'quick': {
      const at = quickAwayUntil(choice.option, now)
      return at ? { at } : { problem: '오늘 저녁 6시가 지났어요. 내일이나 다른 날을 골라 주세요.' }
    }
    case 'custom': {
      const at = parseKstMinute(choice.text)
      return at ? { at } : { problem: '날짜와 시각을 2026-12-30 18:00 처럼 적어 주세요.' }
    }
  }
}

// ---------------------------------------------------------------------------
// 표시
// ---------------------------------------------------------------------------

const WEEKDAY_LABEL = ['월', '화', '수', '목', '금', '토', '일']

/** 주무시는 시간 "23:00 ~ 06:30". 서버 값이 이상하면 그대로 보인다. */
export function describeNight(settings: HouseholdSettingsRow): string {
  const from = parseClock(settings.night_from)
  const to = parseClock(settings.night_to)
  return `${from === null ? settings.night_from : formatClock(from)} ~ ${
    to === null ? settings.night_to : formatClock(to)
  }`
}

/** 확인 시작 "8시간". */
export function describeIdle(idleLimitMin: number): string {
  return formatDuration(idleLimitMin)
}

/** 지금 외출·부재 중인지 (끝 시각이 지금보다 뒤). */
export function isAway(settings: HouseholdSettingsRow, now: Date): boolean {
  return settings.away_until !== null && new Date(settings.away_until).getTime() > now.getTime()
}

/** 외출·부재 끝 "12.28(월) 18:00까지". */
export function formatAwayUntil(value: string | Date): string {
  return `${formatMonthDay(value)}(${WEEKDAY_LABEL[kstWeekday(value)]}) ${formatHourMinute(value)}까지`
}

/** 누가 바꿨는지 (처리 기록의 이름 규칙과 같다, I3 5절). */
export function editorName(settings: HouseholdSettingsRow, editor: MemberRow | null): string {
  if (settings.updated_by === null) return '삭제된 사용자'
  if (editor === null) return '이전 구성원'
  return editor.display_name ?? (editor.role === 'staff' ? '담당자' : '보호자')
}

/** 바꾼 사람·시각 "보호자2가 12.25 10:05에 바꿈". 아무도 바꾸지 않았으면(기본값) null. */
export function changeNote(settings: HouseholdSettingsRow, editor: MemberRow | null): string | null {
  if (settings.updated_at === null) return null
  return `${withSubjectParticle(editorName(settings, editor))} ${formatDateTime(settings.updated_at)}에 바꿈`
}

/** 서버 값을 대화상자의 처음 값으로. 시각이 10분 단위가 아니면 내려서 맞춘다. */
export function draftFrom(settings: HouseholdSettingsRow, now: Date): SettingsDraft {
  const floorStep = (value: number | null, fallback: number) =>
    value === null ? fallback : value - (value % SETTINGS_STEP_MIN)
  return {
    nightFromMin: floorStep(parseClock(settings.night_from), DEFAULT_NIGHT_FROM_MIN),
    nightToMin: floorStep(parseClock(settings.night_to), DEFAULT_NIGHT_TO_MIN),
    idleLimitMin: settings.idle_limit_min,
    awayUntil: isAway(settings, now) ? new Date(settings.away_until as string) : null,
  }
}

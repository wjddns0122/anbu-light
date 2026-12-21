// 가구 상세(D3)와 방문 결과 입력(D4)에서만 쓰는 계산과 표시.
// 정의는 서버–앱 약속 I3 5·6절과 10절 2·18번을 따른다.
import { hasAction } from './alert-view.ts'
import type { AlertWithActions, MetWith, VisitResultRow } from './db.ts'
import { formatDateTime, formatHourMinute, kstDayNumber } from './format.ts'

const MINUTE_MS = 60 * 1000

/** 방문해서 만난 사람 (D4의 선택지 순서). */
export const MET_WITH_OPTIONS = [
  { value: 'self', label: '본인' },
  { value: 'family', label: '가족' },
  { value: 'neighbor', label: '이웃' },
  { value: 'none', label: '못 만남' },
] as const satisfies readonly { value: MetWith; label: string }[]

export const MET_WITH_LABEL: Record<MetWith, string> = {
  self: '본인',
  family: '가족',
  neighbor: '이웃',
  none: '못 만남',
}

/** 메모 길이 한도 (I3 5절: 500자 이내). */
export const MEMO_MAX_LENGTH = 500

/** 방문 시각이 지금보다 이만큼까지 앞서도 받는다 (I3 6절: 지금 + 5분 이하). */
export const VISITED_AT_AHEAD_MINUTES = 5

/** 짧은 시각. 오늘이면 "09:30", 다른 날이면 "12.29 21:14" (시각만 쓰면 오늘로 읽히기 때문). */
export function formatWhen(value: string | Date, now: Date): string {
  return kstDayNumber(value) === kstDayNumber(now) ? formatHourMinute(value) : formatDateTime(value)
}

/** 두 시각 사이의 분 (내림). 뒤가 앞보다 이르면 0. */
export function minutesFrom(from: string | Date, to: string | Date): number {
  return Math.max(0, Math.floor((new Date(to).getTime() - new Date(from).getTime()) / MINUTE_MS))
}

/** "8시간 53분", "25분", "6시간" */
export function formatDuration(totalMinutes: number): string {
  const hours = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  if (hours === 0) return `${minutes}분`
  if (minutes === 0) return `${hours}시간`
  return `${hours}시간 ${minutes}분`
}

/** 이름 뒤에 "이/가"를 붙인다. 숫자로 끝나는 별칭(보호자2)도 읽는 소리에 맞춘다. */
export function withSubjectParticle(name: string): string {
  const last = name.at(-1) ?? ''
  const code = last.charCodeAt(0)
  let hasFinalConsonant = false
  if (code >= 0xac00 && code <= 0xd7a3) {
    hasFinalConsonant = (code - 0xac00) % 28 !== 0
  } else if (last >= '0' && last <= '9') {
    // 영, 일, 삼, 육, 칠, 팔은 받침이 있다.
    hasFinalConsonant = '013678'.includes(last)
  }
  return `${name}${hasFinalConsonant ? '이' : '가'}`
}

/**
 * 방문 결과를 기다리는 알림: 방문 요청 기록이 있는데 방문 결과가 없는 알림.
 * 닫힌 알림도 넣는다 (보호자가 먼저 닫았어도 담당자는 결과를 남길 수 있다, I3 10절 18번).
 */
export function awaitingVisitResult(
  alerts: AlertWithActions[],
  results: VisitResultRow[],
): AlertWithActions[] {
  const withResult = new Set(results.map((result) => result.alert_id))
  return alerts.filter((alert) => hasAction(alert, 'visit_requested') && !withResult.has(alert.id))
}

// sv-SE 표기가 "2026-12-30 10:20" 꼴이라 그대로 쓴다. 시각은 한국 시간.
const kstMinuteFormat = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Asia/Seoul',
  dateStyle: 'short',
  timeStyle: 'short',
})

/** 입력칸에 쓰는 한국 시간 "2026-12-30 10:20". */
export function formatKstMinute(value: string | Date): string {
  return kstMinuteFormat.format(new Date(value))
}

/** "2026-12-30 10:20"(한국 시간)을 시각으로 바꾼다. 모양이 틀리거나 없는 날짜·시각이면 null. */
export function parseKstMinute(text: string): Date | null {
  const match = /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2})$/.exec(text.trim())
  if (!match) return null
  const date = new Date(`${match[1]}T${match[2]}:00+09:00`)
  // 12월 32일처럼 없는 날짜는 다른 날로 넘어가므로 되돌려 적어서 같은지 본다.
  return Number.isNaN(date.getTime()) || formatKstMinute(date) !== text.trim() ? null : date
}

export type VisitedAtCheck = { at: Date } | { problem: string }

/**
 * 방문 시각을 확인한다: 알림이 생긴 뒤부터 지금 + 5분까지만 받는다 (I3 6절).
 * 입력은 분 단위라서, 알림이 생긴 바로 그 분을 적었으면 알림이 생긴 시각으로 맞춘다.
 */
export function checkVisitedAt(text: string, alertCreatedAt: string, now: Date): VisitedAtCheck {
  const parsed = parseKstMinute(text)
  if (!parsed) return { problem: '날짜와 시각을 2026-12-30 10:20 처럼 적어 주세요.' }

  const created = new Date(alertCreatedAt)
  const at = parsed < created && created.getTime() - parsed.getTime() < MINUTE_MS ? created : parsed
  if (at < created) {
    return { problem: `알림이 생긴 시각(${formatKstMinute(created)})보다 이를 수 없어요.` }
  }
  if (at.getTime() > now.getTime() + VISITED_AT_AHEAD_MINUTES * MINUTE_MS) {
    return { problem: '아직 오지 않은 시각이에요. 방문한 시각을 적어 주세요.' }
  }
  return { at }
}

// 알림 이력(D5)과 통계(D6, PRD F11) 화면의 집계.
// 서버가 집계 뷰(B11)를 주기 전까지 화면이 `alerts`·`alert_actions`로 계산한다 (I3 10절 9번, 앱과 같은 정의).
// 여기에 넘기는 알림은 시험 알림을 뺀 것이어야 한다 (`realAlerts`, I3 1절 7번).
import {
  alertTime,
  guardianAckMinutes,
  guardianAckWithin,
  median,
  medianGuardianAckMinutes,
} from './alert-view.ts'
import { CLOSE_REASONS } from './alert-labels.ts'
import type { AlertRow, AlertWithActions } from './db.ts'
import { kstDayNumber, kstHour, kstMonthKey, kstWeekday } from './format.ts'
import type { AlertKind, CloseReason } from './types.ts'

const HOUR_MS = 60 * 60 * 1000

/** 통계 기간. month = 이번 달, pilot = 시범 운영 전체. */
export type StatsPeriod = 'month' | 'pilot'

/** 시범 운영 기간 (PRD 9장 D6: 12.30~1.11, 한국 시간, 양 끝 날 포함). */
export const PILOT = {
  firstDate: '2026-12-30T00:00:00+09:00',
  lastDate: '2027-01-11T00:00:00+09:00',
  label: '12.30~1.11',
} as const

/** 통계에서 묶어 보는 알림 종류 (온도 높음·낮음은 "온도" 하나로 센다). 차트에 나오는 순서. */
export const STATS_ALERT_KINDS = ['no_response', 'offline', 'temperature', 'emergency'] as const

export type StatsAlertKind = (typeof STATS_ALERT_KINDS)[number]

const KIND_GROUP: Record<AlertKind, StatsAlertKind> = {
  emergency: 'emergency',
  no_response: 'no_response',
  offline: 'offline',
  temp_high: 'temperature',
  temp_low: 'temperature',
}

/** 알림 종류를 통계 묶음으로 (온도 높음·낮음 → 온도). */
export function statsKindOf(kind: AlertKind): StatsAlertKind {
  return KIND_GROUP[kind]
}

/** 야간으로 보는 시간대 (0시부터 6시 전까지, 한국 시간). */
const NIGHT_END_HOUR = 6

/** 종료 사유별 건수 (종료된 알림만). */
export function closeReasonCounts(list: AlertRow[]): Record<CloseReason, number> {
  const counts = Object.fromEntries(CLOSE_REASONS.map((reason) => [reason, 0])) as Record<
    CloseReason,
    number
  >
  for (const alert of list) {
    if (alert.state === 'closed' && alert.close_reason) counts[alert.close_reason] += 1
  }
  return counts
}

/** 기간의 날짜 범위 (한국 시간 날짜 번호, 양 끝 포함). */
type DayRange = { firstDay: number; lastDay: number }

function periodRange(period: StatsPeriod, now: Date): DayRange {
  if (period === 'pilot') {
    return { firstDay: kstDayNumber(PILOT.firstDate), lastDay: kstDayNumber(PILOT.lastDate) }
  }
  const monthKey = kstMonthKey(now)
  const [year, month] = monthKey.split('-').map(Number)
  // 다음 달 1일 0시(한국 시간)의 하루 전이 이번 달 마지막 날이다.
  const nextMonthStart = new Date(Date.UTC(year, month, 1) - 9 * HOUR_MS)
  return {
    firstDay: kstDayNumber(`${monthKey}-01T00:00:00+09:00`),
    lastDay: kstDayNumber(nextMonthStart) - 1,
  }
}

export type WeeklyAck = {
  /** "1주", "2주" (기간 첫날부터 7일씩). */
  label: string
  /** 그 주의 보호자 확인 시간 중앙값(분). 확인된 알림이 없으면 null. */
  value: number | null
}

export type StatsSnapshot = {
  /** 기간이 시작됐는지. 시작 전이면 아래 값은 모두 비어 있다. */
  started: boolean
  /** 그 기간의 알림 수. */
  total: number
  /** 종류별 알림 수. 합이 total이다. */
  kinds: Record<StatsAlertKind, number>
  /** 알림 발생 → 보호자 확인까지 걸린 시간의 중앙값(분). 확인된 알림이 없으면 null. */
  medianAckMinutes: number | null
  /** 보호자가 30분 안에 확인한 알림 수. */
  ackWithin30: number
  /** 기관 단계 알림 수 (`stage = 'agency'`, 비상 포함). */
  agencyStage: number
  /** 기관 단계 알림 가운데 비상 버튼 알림 수 (처음부터 기관 단계다). */
  agencyEmergency: number
  /** 기관 단계 알림 가운데 야간(0~6시)에 일어난 알림 수. */
  agencyNight: number
  /** 종료된 알림 수. */
  closed: number
  /** 종료 사유별 건수. */
  closeReasons: Record<CloseReason, number>
  /** 종료된 알림 가운데 보호자 단계에서 끝난 것 / 기관 단계까지 간 것. */
  endedAtGuardian: number
  endedAtAgency: number
  /** 요일별 알림 수 (월~일, 7칸). */
  weekday: number[]
  /** 주별 확인 시간 중앙값. 지난 주와 이번 주까지만 있다. */
  weeklyAck: WeeklyAck[]
  /**
   * 요약 카드의 작은 추이선: 기간 첫날부터 그 날까지 쌓인 값 (왼쪽이 옛날, 오늘까지).
   * 계산할 값이 아직 없는 날은 빠진다.
   */
  sparklines: {
    alerts: number[]
    ackMinutes: number[]
    falseAlarmPercent: number[]
    agencyStage: number[]
  }
}

const isAgency = (alert: AlertRow) => alert.stage === 'agency'
const isClosed = (alert: AlertRow) => alert.state === 'closed'

/** 한 기간의 통계. `alerts`는 시험 알림을 뺀 것. */
export function computeStats(
  alerts: AlertWithActions[],
  period: StatsPeriod,
  now: Date,
): StatsSnapshot {
  const { firstDay, lastDay } = periodRange(period, now)
  const today = kstDayNumber(now)
  const started = today >= firstDay
  const dayOf = (alert: AlertRow) => kstDayNumber(alertTime(alert))

  const list = started
    ? alerts.filter((alert) => dayOf(alert) >= firstDay && dayOf(alert) <= lastDay)
    : []
  const closed = list.filter(isClosed)
  const agency = list.filter(isAgency)

  const kinds: Record<StatsAlertKind, number> = {
    no_response: 0,
    offline: 0,
    temperature: 0,
    emergency: 0,
  }
  const weekday = [0, 0, 0, 0, 0, 0, 0]
  for (const alert of list) {
    kinds[KIND_GROUP[alert.kind]] += 1
    weekday[kstWeekday(alertTime(alert))] += 1
  }

  // 지난 날(오늘까지)만 주와 추이선에 넣는다.
  const lastElapsedDay = Math.min(lastDay, today)
  const elapsedDays = started ? lastElapsedDay - firstDay + 1 : 0
  const weekCount = Math.ceil(elapsedDays / 7)
  const weeklyAck: WeeklyAck[] = Array.from({ length: weekCount }, (_, week) => ({
    label: `${week + 1}주`,
    value: medianGuardianAckMinutes(
      list.filter((alert) => Math.floor((dayOf(alert) - firstDay) / 7) === week),
    ),
  }))

  const sparklines: StatsSnapshot['sparklines'] = {
    alerts: [],
    ackMinutes: [],
    falseAlarmPercent: [],
    agencyStage: [],
  }
  for (let day = firstDay; day < firstDay + elapsedDays; day += 1) {
    const soFar = list.filter((alert) => dayOf(alert) <= day)
    sparklines.alerts.push(soFar.length)
    sparklines.agencyStage.push(soFar.filter(isAgency).length)
    const ack = median(
      soFar.map(guardianAckMinutes).filter((value): value is number => value !== null),
    )
    if (ack !== null) sparklines.ackMinutes.push(ack)
    const closedSoFar = soFar.filter(isClosed)
    if (closedSoFar.length > 0) {
      sparklines.falseAlarmPercent.push(
        (closedSoFar.filter((alert) => alert.close_reason === 'false_alarm').length /
          closedSoFar.length) *
          100,
      )
    }
  }

  return {
    started,
    total: list.length,
    kinds,
    medianAckMinutes: medianGuardianAckMinutes(list),
    ackWithin30: guardianAckWithin(list, 30),
    agencyStage: agency.length,
    agencyEmergency: agency.filter((alert) => alert.kind === 'emergency').length,
    agencyNight: agency.filter((alert) => kstHour(alertTime(alert)) < NIGHT_END_HOUR).length,
    closed: closed.length,
    closeReasons: closeReasonCounts(list),
    endedAtGuardian: closed.filter((alert) => !isAgency(alert)).length,
    endedAtAgency: closed.filter(isAgency).length,
    weekday,
    weeklyAck,
    sparklines,
  }
}

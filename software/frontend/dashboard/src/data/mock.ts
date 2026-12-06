// 화면 개발용 가짜 데이터.
// 가구·알림은 프런트 공용 software/frontend/mock/data.json을 그대로 읽고,
// 서버에 아직 없는 집계(추이, 시간별 움직임 등)는 아래에 "예시"로 둔다.
// 서버–앱 약속(I3)이 정해지면 이 파일을 Supabase 조회로 바꾼다.
import raw from '../../../mock/data.json'
import {
  HOUSEHOLD_STATUSES,
  type Alert,
  type Household,
  type HouseholdStatus,
} from './types.ts'

/** 기준 시각. 가짜 데이터는 2026-12-30 10:05 (KST)에 멈춰 있다. */
export const now = new Date(raw.now)

const statusRank = (status: HouseholdStatus) => HOUSEHOLD_STATUSES.indexOf(status)

/** 위험한 가구부터 (emergency > alert > offline > checking > normal). */
export const households: Household[] = (raw.households as Household[])
  .slice()
  .sort((a, b) => statusRank(a.status) - statusRank(b.status))

export const alerts: Alert[] = raw.alerts as Alert[]

export function findHousehold(id: string): Household | undefined {
  return households.find((household) => household.id === id)
}

export function countByStatus(): Record<HouseholdStatus, number> {
  const counts = { emergency: 0, alert: 0, offline: 0, checking: 0, normal: 0 }
  for (const household of households) counts[household.status] += 1
  return counts
}

// ---------------------------------------------------------------------------
// 아래는 모두 예시 값이다 (서버 집계가 생기면 지운다).
// ---------------------------------------------------------------------------

/**
 * 가구별 최근 24시간의 시간별 움직임 감지 횟수.
 * 0번이 24시간 전(어제 11시), 23번이 지금 시간대(오늘 10시).
 */
export const hourlyMotion: Record<string, number[]> = {
  'h-001': [4, 2, 2, 2, 0, 2, 2, 5, 6, 4, 2, 2, 0, 0, 0, 2, 2, 2, 4, 5, 4, 2, 5, 2],
  'h-002': [7, 10, 6, 11, 9, 7, 10, 6, 7, 5, 4, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'h-003': [5, 6, 4, 5, 7, 6, 4, 2, 2, 2, 0, 0, 0, 0, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0],
  'h-004': [6, 5, 7, 6, 5, 4, 6, 5, 4, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0],
  'h-005': [5, 6, 7, 6, 5, 7, 6, 5, 4, 2, 2, 2, 0, 0, 0, 0, 0, 0, 2, 7, 17, 22, 11, 9],
}

/** 시간별 움직임 막대의 가장 큰 값 (막대 높이 기준). */
export const HOURLY_MOTION_MAX = 22

export type AlertTrendPoint = {
  /** ISO 날짜 (KST 자정). */
  date: string
  /** 보호자 단계에서 끝난 알림 수. */
  guardian: number
  /** 기관 단계까지 간 알림 수. */
  agency: number
}

const trendGuardian30 = [
  0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 2, 0, 0, 1,
]
const trendAgency30 = [
  0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
]

const DAY_MS = 24 * 60 * 60 * 1000

/** 최근 `days`일의 알림 발생 추이 (오늘 포함). 30일 예시를 이어 붙여 만든다. */
export function alertTrend(days: number): AlertTrendPoint[] {
  const points: AlertTrendPoint[] = []
  for (let i = 0; i < days; i += 1) {
    const offset = days - 1 - i
    const patternIndex = (((29 - offset) % 30) + 30) % 30
    points.push({
      date: new Date(now.getTime() - offset * DAY_MS).toISOString(),
      guardian: trendGuardian30[patternIndex],
      agency: trendAgency30[patternIndex],
    })
  }
  return points
}

/** 요약 카드의 작은 추이선. */
export const summarySparklines = {
  attention: [1, 1, 1, 2, 2, 2, 1, 1, 1, 2, 2, 3],
  monthlyAlerts: [3, 3, 4, 5, 5, 6, 7, 8, 8, 9, 10, 12],
  ackMinutes: [24, 22, 16, 14, 15, 16, 12, 7, 8, 10, 8, 8],
  offlineDevices: [0, 0, 0, 1, 2, 1, 0, 0, 0, 0, 1, 1],
}

/** 이번 달 집계. */
export const monthlySummary = {
  alertCount: 12,
  alertDiffFromLastMonth: 2,
  medianAckMinutes: 8,
  ackWithin30MinPercent: 83,
}

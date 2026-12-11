// D6 통계(PRD F11) 화면 개발용 예시 값. 모두 가짜 숫자다.
// 서버 집계가 생기면 이 파일을 조회로 바꾼다 (서버–앱 약속 I3 확정 뒤).
import { monthlySummary } from './mock.ts'
import type { CloseReason } from './types.ts'

/** 통계 기간. month = 이번 달, pilot = 시범 운영 전체(12.30~1.11). */
export type StatsPeriod = 'month' | 'pilot'

/** 통계에서 묶어 보는 알림 종류 (온도 높음·낮음은 "온도" 하나로 센다). 차트에 나오는 순서. */
export const STATS_ALERT_KINDS = ['no_response', 'offline', 'temperature', 'emergency'] as const

export type StatsAlertKind = (typeof STATS_ALERT_KINDS)[number]

export type StatsSnapshot = {
  /** 종류별 알림 수. 합이 그 기간의 전체 알림 수다. */
  alertsByKind: Record<StatsAlertKind, number>
  /** 알림 발생 → 보호자 확인까지 걸린 시간의 중앙값(분). */
  medianAckMinutes: number
  /** 보호자가 30분 안에 확인한 알림 수. 나머지는 기관 단계로 넘어간다. */
  ackWithin30Count: number
  /** 기관 단계 알림에 붙이는 한 줄 설명. */
  agencyStageNote: string
  /** 요일별 알림 수 (월~일, 7칸). */
  alertsByWeekday: number[]
  /** 주별 확인 시간 중앙값(분). 0번이 1주. */
  weeklyAckMinutes: number[]
  /** 알림을 끝낼 때 고른 사유별 건수. */
  closeReasons: Record<CloseReason, number>
  /** 요약 카드의 작은 추이선 (왼쪽이 옛날). */
  sparklines: {
    alerts: number[]
    ackMinutes: number[]
    falseAlarmPercent: number[]
    agencyStage: number[]
  }
}

export const statsByPeriod: Record<StatsPeriod, StatsSnapshot> = {
  // 가구 목록 화면의 요약(이번 달 12건, 중앙값 8분, 30분 안 83%)과 맞춘 값.
  month: {
    alertsByKind: { no_response: 6, offline: 3, temperature: 2, emergency: 1 },
    medianAckMinutes: monthlySummary.medianAckMinutes,
    ackWithin30Count: 10,
    agencyStageNote: '기관 단계 2건은 모두 야간(0~6시)에 발생 (예시)',
    alertsByWeekday: [1, 3, 2, 1, 2, 2, 1],
    weeklyAckMinutes: [14, 11, 9, 8, 7],
    closeReasons: { normal: 5, outing: 3, hospital: 1, ems: 0, device_issue: 1, false_alarm: 2 },
    sparklines: {
      alerts: [3, 5, 4, 6, 8, 10, 12],
      ackMinutes: [14, 11, 9, 8, 7, 8, 8],
      falseAlarmPercent: [30, 25, 22, 20, 18, 17, 17],
      agencyStage: [0, 1, 1, 1, 2, 2, 2],
    },
  },
  pilot: {
    alertsByKind: { no_response: 9, offline: 5, temperature: 3, emergency: 2 },
    medianAckMinutes: 10,
    ackWithin30Count: 16,
    agencyStageNote: '기관 단계 3건 중 2건은 야간(0~6시)에 발생 (예시)',
    alertsByWeekday: [2, 4, 3, 2, 3, 3, 2],
    weeklyAckMinutes: [11, 9],
    closeReasons: { normal: 8, outing: 4, hospital: 2, ems: 1, device_issue: 1, false_alarm: 3 },
    sparklines: {
      alerts: [2, 4, 7, 9, 12, 15, 19],
      ackMinutes: [13, 12, 11, 10, 9, 10, 10],
      falseAlarmPercent: [25, 22, 20, 18, 17, 16, 16],
      agencyStage: [0, 1, 1, 2, 2, 3, 3],
    },
  },
}

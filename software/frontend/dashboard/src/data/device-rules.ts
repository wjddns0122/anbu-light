// 기기 관리 화면에서 쓰는 기준. 판정은 서버가 하고, 화면은 안내·표시에만 쓴다.
import { OFFLINE_AFTER_MINUTES } from './thresholds.ts'

/**
 * 연결 끊김 단계 (PRD 5장 S5, 9장 D5).
 * 마지막 수신 뒤 10분 → "연결 끊김" 표시, 1시간 → 보호자 알림, 6시간 → 기관 목록.
 */
export const OFFLINE_STEP_MINUTES = {
  mark: OFFLINE_AFTER_MINUTES,
  guardian: 60,
  agency: 360,
} as const

/** 움직임이 없을 때 확인을 시작하는 기준 시간 (PRD 5장 S2, 6.2 A2: 처음 14일은 8시간 고정). */
export const NO_MOTION_HOURS = 8

/** 시범 운영 안내 (PRD 9장 D6·D8). 서버가 주는 값이 아니라 고정 안내 글이다. */
export const PILOT = {
  startedMonth: '2026-12',
  area: '노원구',
} as const

const MINUTE_MS = 60 * 1000

/** 두 시각 사이의 분. 초는 버리고 센다 (05:40:02 → 10:05:00 은 265분). */
export function minutesBetween(from: string | Date, to: string | Date): number {
  const fromMinute = Math.floor(new Date(from).getTime() / MINUTE_MS)
  const toMinute = Math.floor(new Date(to).getTime() / MINUTE_MS)
  return toMinute - fromMinute
}

/** 어떤 시각에서 `minutes`분 뒤. */
export function addMinutes(value: string | Date, minutes: number): Date {
  return new Date(new Date(value).getTime() + minutes * MINUTE_MS)
}

/** "4시간 25분", "25분", "6시간" */
export function formatDuration(totalMinutes: number): string {
  const hours = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  if (hours === 0) return `${minutes}분`
  if (minutes === 0) return `${hours}시간`
  return `${hours}시간 ${minutes}분`
}

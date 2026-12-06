// 기기 관리 화면에서 쓰는 기준. 판정은 서버가 하고, 화면은 안내·표시에만 쓴다.

/**
 * 연결 끊김 단계 (PRD 5장 S5, 9장 D5).
 * 마지막 수신 뒤 10분 → "연결 끊김" 표시, 1시간 → 보호자 알림, 6시간 → 기관 목록.
 */
export const OFFLINE_STEP_MINUTES = {
  mark: 10,
  guardian: 60,
  agency: 360,
} as const

/** 움직임이 없을 때 확인을 시작하는 기준 시간 (PRD 5장 S2, 6.2 A2: 처음 14일은 8시간 고정). */
export const NO_MOTION_HOURS = 8

/** 와이파이 신호 칸 수 (1~4). */
export type SignalLevel = 1 | 2 | 3 | 4

/**
 * 신호 세기(dBm)를 칸 수로 바꾼다.
 * 예시 기준이다. 기기가 보내는 값을 실측한 뒤 정한다.
 */
export function wifiSignalLevel(rssiDbm: number): SignalLevel {
  if (rssiDbm >= -65) return 4
  if (rssiDbm >= -70) return 3
  if (rssiDbm >= -75) return 2
  return 1
}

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

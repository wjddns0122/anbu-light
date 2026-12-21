// 가구 상태(`household_status`) 한 줄을 화면에 보일 때의 규칙 (I3 3절, 10절 11·12번).
import type { HouseholdStatusRow } from './db.ts'
import { OFFLINE_AFTER_MINUTES, SERVER_DELAY_MINUTES } from './thresholds.ts'

const MINUTE_MS = 60 * 1000

/** 상태 옆에 함께 보이는 짧은 표시. */
export type Note = {
  label: string
  /** neutral = 참고, warn = 살펴볼 것, danger = 지금 확인할 것. */
  tone: 'neutral' | 'warn' | 'danger'
}

/** 기관이 지금 확인해야 하는 가구인지: 열린 기관 단계 알림이 있다 (I3 10절 12번). */
export function needsAttention(row: HouseholdStatusRow): boolean {
  return row.agency_alert_count > 0
}

/**
 * 기기가 끊겨 있는지. 기기가 없는 가구는 세지 않고, 아직 한 번도 보내지 않은 기기는 센다 (I3 10절 11번).
 */
export function isDeviceOffline(row: HouseholdStatusRow, now: Date): boolean {
  if (row.device_id === null) return false
  if (row.last_seen_at === null) return true
  return new Date(row.last_seen_at).getTime() < now.getTime() - OFFLINE_AFTER_MINUTES * MINUTE_MS
}

/** 서버가 값을 다시 계산하지 못하고 있는지 (예약 작업이 멈췄다). */
export function isServerDelayed(statusAt: string | null, now: Date): boolean {
  if (statusAt === null) return false
  return new Date(statusAt).getTime() < now.getTime() - SERVER_DELAY_MINUTES * MINUTE_MS
}

/** 가장 오래된 계산 시각. 이 시각까지는 모든 가구의 값이 맞다. 기기가 하나도 없으면 null. */
export function oldestStatusAt(rows: HouseholdStatusRow[]): string | null {
  return rows.reduce<string | null>((oldest, row) => {
    if (row.status_at === null) return oldest
    return oldest === null || new Date(row.status_at) < new Date(oldest) ? row.status_at : oldest
  }, null)
}

/** 가구 상태 옆에 함께 보일 표시들. */
export function householdNotes(row: HouseholdStatusRow, now: Date): Note[] {
  const notes: Note[] = []
  if (needsAttention(row)) notes.push({ label: '기관 단계', tone: 'danger' })
  if (row.open_alert_test_mode) notes.push({ label: '시험', tone: 'neutral' })
  if (row.open_alert_count > 1) notes.push({ label: `열린 알림 ${row.open_alert_count}건`, tone: 'neutral' })
  if (row.device_id === null) notes.push({ label: '기기 없음', tone: 'neutral' })
  else if (row.last_seen_at === null) notes.push({ label: '아직 수신 없음', tone: 'warn' })
  if (isDeviceOffline(row, now) && row.check_started_at !== null) {
    notes.push({ label: '확인 중 끊김', tone: 'warn' })
  }
  if (row.sensor_error_at !== null) notes.push({ label: '센서 점검 필요', tone: 'warn' })
  return notes
}

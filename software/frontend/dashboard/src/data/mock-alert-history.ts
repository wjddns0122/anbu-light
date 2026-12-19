// 알림 이력 화면(D5)용 가짜 데이터와 집계.
// 공용 가짜 데이터(software/frontend/mock/data.json)의 알림 4건에, 화면을 채우려고
// 지난 알림 몇 건을 "예시"로 더한다. 서버 조회가 생기면 예시와 집계를 모두 서버 값으로 바꾼다.
import { alerts, now } from './mock.ts'
import type { Alert, AlertKind, CloseReason } from './types.ts'

/** 예시: 공용 가짜 데이터에 없는 지난 알림 (별칭·가짜 이름만 쓴다). */
const pastAlertsExample: Alert[] = [
  {
    id: 'a-071',
    household_id: 'h-005',
    kind: 'no_response',
    stage: 'guardian',
    state: 'closed',
    created_at: '2026-12-14T15:20:00+09:00',
    closed_at: '2026-12-14T15:41:00+09:00',
    close_reason: 'outing',
    actions: [
      { at: '2026-12-14T15:20:01+09:00', by: 'system', type: 'notified_guardian' },
      { at: '2026-12-14T15:28:10+09:00', by: '보호자5', type: 'acknowledged' },
      { at: '2026-12-14T15:41:00+09:00', by: '보호자5', type: 'closed', reason: 'outing' },
    ],
  },
  {
    id: 'a-064',
    household_id: 'h-005',
    kind: 'offline',
    stage: 'agency',
    state: 'closed',
    created_at: '2026-12-08T11:05:00+09:00',
    closed_at: '2026-12-08T13:20:00+09:00',
    close_reason: 'device_issue',
    actions: [
      { at: '2026-12-08T11:05:01+09:00', by: 'system', type: 'notified_guardian' },
      { at: '2026-12-08T11:35:01+09:00', by: 'system', type: 'notified_agency' },
      { at: '2026-12-08T13:05:00+09:00', by: '담당자1', type: 'acknowledged' },
      { at: '2026-12-08T13:20:00+09:00', by: '담당자1', type: 'closed', reason: 'device_issue' },
    ],
  },
  {
    id: 'a-052',
    household_id: 'h-004',
    kind: 'no_response',
    stage: 'guardian',
    state: 'closed',
    created_at: '2026-12-02T14:35:00+09:00',
    closed_at: '2026-12-02T15:02:00+09:00',
    close_reason: 'normal',
    actions: [
      { at: '2026-12-02T14:35:01+09:00', by: 'system', type: 'notified_guardian' },
      { at: '2026-12-02T14:46:00+09:00', by: '보호자4', type: 'acknowledged' },
      { at: '2026-12-02T15:02:00+09:00', by: '보호자4', type: 'closed', reason: 'normal' },
    ],
  },
  {
    id: 'a-038',
    household_id: 'h-002',
    kind: 'no_response',
    stage: 'guardian',
    state: 'closed',
    created_at: '2026-11-19T08:50:00+09:00',
    closed_at: '2026-11-19T09:30:00+09:00',
    close_reason: 'normal',
    actions: [
      { at: '2026-11-19T08:50:01+09:00', by: 'system', type: 'notified_guardian' },
      { at: '2026-11-19T09:04:00+09:00', by: '보호자2', type: 'acknowledged' },
      { at: '2026-11-19T09:30:00+09:00', by: '보호자2', type: 'closed', reason: 'normal' },
    ],
  },
  {
    id: 'a-021',
    household_id: 'h-003',
    kind: 'offline',
    stage: 'guardian',
    state: 'closed',
    created_at: '2026-10-27T19:40:00+09:00',
    closed_at: '2026-10-27T20:30:00+09:00',
    close_reason: 'device_issue',
    actions: [
      { at: '2026-10-27T19:40:01+09:00', by: 'system', type: 'notified_guardian' },
      { at: '2026-10-27T20:02:00+09:00', by: '보호자3', type: 'acknowledged' },
      { at: '2026-10-27T20:30:00+09:00', by: '보호자3', type: 'closed', reason: 'device_issue' },
    ],
  },
]

/** 전체 알림 (공용 가짜 데이터 + 예시). */
export const alertHistory: Alert[] = [...alerts, ...pastAlertsExample]

// ---------------------------------------------------------------------------
// 집계. 서버가 집계를 주기 전까지 화면에서 계산한다.
// ---------------------------------------------------------------------------

const DAY_MS = 24 * 60 * 60 * 1000
const KST_OFFSET_MS = 9 * 60 * 60 * 1000

/** 한국 시간 기준 날짜 번호 (하루에 1씩 커진다). */
function kstDayNumber(value: string | Date): number {
  return Math.floor((new Date(value).getTime() + KST_OFFSET_MS) / DAY_MS)
}

/** 날짜 번호를 그 날의 ISO 시각(KST 정오)으로 되돌린다. 표시용. */
function kstDayToIso(dayNumber: number): string {
  return new Date(dayNumber * DAY_MS - KST_OFFSET_MS + DAY_MS / 2).toISOString()
}

/** 최근 `days`일(오늘 포함)에 생긴 알림. */
export function alertsInLastDays(days: number): Alert[] {
  const firstDay = kstDayNumber(now) - (days - 1)
  return alertHistory.filter((alert) => kstDayNumber(alert.created_at) >= firstDay)
}

/** 진행 중(종료 전)을 먼저, 그 안에서는 최신 순. */
export function sortForHistory(list: Alert[]): Alert[] {
  return list.slice().sort((a, b) => {
    const aClosed = a.state === 'closed' ? 1 : 0
    const bClosed = b.state === 'closed' ? 1 : 0
    if (aClosed !== bClosed) return aClosed - bClosed
    return new Date(b.created_at).getTime() - new Date(a.created_at).getTime()
  })
}

/** 알림 발생부터 첫 확인까지 걸린 분. 아직 확인 전이면 null. */
export function minutesToAck(alert: Alert): number | null {
  const ack = alert.actions.find((action) => action.type === 'acknowledged')
  if (!ack) return null
  return (new Date(ack.at).getTime() - new Date(alert.created_at).getTime()) / 60000
}

/** 마지막으로 처리한 사람 (시스템이 보낸 알림은 뺀다). 없으면 null. */
export function handledBy(alert: Alert): string | null {
  const byPerson = alert.actions.filter((action) => action.by !== 'system')
  return byPerson.length > 0 ? byPerson[byPerson.length - 1].by : null
}

/** 일별 막대에서 묶어 보여 주는 종류 (온도 높음·낮음은 "온도" 하나로). */
export type DailyAlertGroup = 'emergency' | 'no_response' | 'offline' | 'temp'

const KIND_GROUP: Record<AlertKind, DailyAlertGroup> = {
  emergency: 'emergency',
  no_response: 'no_response',
  offline: 'offline',
  temp_high: 'temp',
  temp_low: 'temp',
}

export type DailyAlertCount = {
  /** 그 날의 ISO 시각 (KST 정오). */
  date: string
  counts: Record<DailyAlertGroup, number>
}

/** 최근 `days`일의 날짜별·종류별 알림 수 (오래된 날부터). */
export function dailyAlertCounts(days: number): DailyAlertCount[] {
  const firstDay = kstDayNumber(now) - (days - 1)
  const result: DailyAlertCount[] = []
  for (let i = 0; i < days; i += 1) {
    result.push({
      date: kstDayToIso(firstDay + i),
      counts: { emergency: 0, no_response: 0, offline: 0, temp: 0 },
    })
  }
  for (const alert of alertHistory) {
    const index = kstDayNumber(alert.created_at) - firstDay
    if (index >= 0 && index < days) result[index].counts[KIND_GROUP[alert.kind]] += 1
  }
  return result
}

/** 종료 사유별 건수 (종료된 알림만). */
export function closeReasonCounts(list: Alert[]): Record<CloseReason, number> {
  const counts: Record<CloseReason, number> = {
    normal: 0,
    outing: 0,
    hospital: 0,
    ems: 0,
    device_issue: 0,
    false_alarm: 0,
  }
  for (const alert of list) {
    if (alert.state === 'closed' && alert.close_reason) counts[alert.close_reason] += 1
  }
  return counts
}

/** 보호자 단계에서 확인된 알림의 "확인까지" 중앙값(분). 확인된 알림이 없으면 null. */
export function medianGuardianAckMinutes(list: Alert[]): number | null {
  const minutes = list
    .filter((alert) => alert.stage === 'guardian')
    .map(minutesToAck)
    .filter((value): value is number => value !== null)
    .sort((a, b) => a - b)
  if (minutes.length === 0) return null
  const middle = Math.floor(minutes.length / 2)
  return minutes.length % 2 === 1 ? minutes[middle] : (minutes[middle - 1] + minutes[middle]) / 2
}

/** 기관 방문을 요청한 알림 수. */
export function visitRequestCount(list: Alert[]): number {
  return list.filter(
    (alert) =>
      alert.state === 'visit_requested' ||
      alert.actions.some((action) => action.type === 'visit_requested'),
  ).length
}

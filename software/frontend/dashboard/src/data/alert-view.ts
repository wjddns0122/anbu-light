// 알림과 처리 기록을 화면에 보일 때 쓰는 계산. 정의는 서버–앱 약속 I3 5절과 10절 9번을 따른다
// (앱과 같은 정의를 쓴다). 통계에는 시험 알림을 넣지 않는다.
import type { AlertActionRow, AlertRow, AlertWithActions } from './db.ts'
import { kstDayNumber, kstDayStart } from './format.ts'

/** 알림이 일어난 시각: 기기가 적은 발생 시각이 있으면 그것, 없으면 서버가 받은 시각 (I3 5절). */
export function alertTime(alert: AlertRow): string {
  return alert.occurred_at ?? alert.created_at
}

/** 시험 알림을 뺀 것 (통계용). */
export function realAlerts<T extends AlertRow>(alerts: T[]): T[] {
  return alerts.filter((alert) => !alert.test_mode)
}

/** 처리 기록을 남긴 쪽. unknown = 지금은 역할을 알 수 없는 사람 (삭제된 사용자, 이전 구성원). */
export type Actor = 'system' | 'guardian' | 'staff' | 'unknown'

export function actorOf(action: AlertActionRow): Actor {
  if (action.actor === 'system') return 'system'
  return action.member?.role ?? 'unknown'
}

/** 처리 기록을 남긴 사람의 이름 (I3 5절). */
export function actorName(action: AlertActionRow): string {
  if (action.actor === 'system') return '시스템'
  if (action.member_id === null) return '삭제된 사용자'
  if (action.member === null) return '이전 구성원'
  return action.member.display_name ?? (action.member.role === 'staff' ? '담당자' : '보호자')
}

const RESPONSE_TYPES = ['acknowledged', 'visit_requested', 'closed']

/** 사람이 남긴 확인·방문 요청·종료 기록 (시스템의 자동 종료는 뺀다). 시각 순. */
function memberResponses(alert: AlertWithActions): AlertActionRow[] {
  return alert.alert_actions.filter(
    (action) => action.actor === 'member' && RESPONSE_TYPES.includes(action.type),
  )
}

const minutesAfter = (alert: AlertRow, action: AlertActionRow) =>
  (new Date(action.created_at).getTime() - new Date(alert.created_at).getTime()) / 60000

export type AlertResponse = { at: string; minutes: number; by: Actor; name: string }

/** 사람이 처음 확인(확인·방문 요청·종료)한 때. 아직 아무도 확인하지 않았으면 null. */
export function firstResponse(alert: AlertWithActions): AlertResponse | null {
  const action = memberResponses(alert)[0]
  if (!action) return null
  return {
    at: action.created_at,
    minutes: minutesAfter(alert, action),
    by: actorOf(action),
    name: actorName(action),
  }
}

/** 알림이 생긴 뒤 보호자가 처음 확인하기까지 걸린 분. 담당자의 확인은 넣지 않는다. */
export function guardianAckMinutes(alert: AlertWithActions): number | null {
  const action = memberResponses(alert).find((item) => actorOf(item) === 'guardian')
  return action ? minutesAfter(alert, action) : null
}

/** 마지막으로 처리한 사람의 이름 (시스템 기록은 뺀다). 없으면 null. */
export function lastHandlerName(alert: AlertWithActions): string | null {
  const byPerson = alert.alert_actions.filter((action) => action.actor === 'member')
  return byPerson.length > 0 ? actorName(byPerson[byPerson.length - 1]) : null
}

export function hasAction(alert: AlertWithActions, type: AlertActionRow['type']): boolean {
  return alert.alert_actions.some((action) => action.type === type)
}

/** 끊겼던 기기가 다시 연결됐는데 알림은 아직 열려 있는지 (사람이 닫아야 한다, I3 5절). */
export function isReconnectedButOpen(alert: AlertWithActions): boolean {
  return alert.kind === 'offline' && alert.state !== 'closed' && hasAction(alert, 'reconnected')
}

/** 시스템이 자동으로 닫은 알림인지 (온도 회복, 다시 연결). */
export function isAutoClosed(alert: AlertWithActions): boolean {
  const closed = alert.alert_actions.filter((action) => action.type === 'closed')
  return alert.state === 'closed' && closed.length > 0 && closed.every((a) => a.actor === 'system')
}

/**
 * 알림 상태의 이름. `acknowledged`는 누가 확인했는지에 따라 다르게 쓴다
 * (담당자만 확인했으면 "담당자 확인". 상태값만 보고 "보호자 확인"이라고 쓰지 않는다).
 */
export function alertStateLabel(alert: AlertWithActions): string {
  switch (alert.state) {
    case 'open':
      return '진행 중'
    case 'acknowledged': {
      const acks = alert.alert_actions.filter((action) => action.type === 'acknowledged')
      if (acks.some((action) => actorOf(action) === 'guardian')) return '보호자 확인'
      if (acks.some((action) => actorOf(action) === 'staff')) return '담당자 확인'
      return '확인'
    }
    case 'visit_requested':
      return '방문 요청'
    case 'closed':
      return '종료'
  }
}

/** 처리 기록 한 줄의 이름 (알림 상세의 처리 순서에 쓴다). */
export function actionLabel(action: AlertActionRow): string {
  const by = actorOf(action)
  switch (action.type) {
    case 'notified_guardian':
      return '보호자에게 알림을 보냄'
    case 'notified_agency':
      return '기관 단계로 올라옴'
    case 'acknowledged':
      return by === 'staff' ? '담당자 확인' : by === 'guardian' ? '보호자 확인' : '확인'
    case 'visit_requested':
      return by === 'staff' ? '기관이 방문하기로 함' : '방문 요청'
    case 'closed':
      return by === 'system' ? '자동 종료' : '종료'
    case 'visit_result':
      return '방문 결과 입력'
    case 'emergency_repeated':
      return '비상 버튼을 다시 누름'
    case 'temp_normal':
      return '온도가 정상으로 돌아옴'
    case 'check_ok_late':
      return '늦게 버튼을 눌러 대답함'
    case 'reconnected':
      return '다시 연결됨'
  }
}

/** 진행 중(종료 전)을 먼저, 그 안에서는 최신 순. */
export function sortForHistory<T extends AlertRow>(list: T[]): T[] {
  return list.slice().sort((a, b) => {
    const aClosed = a.state === 'closed' ? 1 : 0
    const bClosed = b.state === 'closed' ? 1 : 0
    if (aClosed !== bClosed) return aClosed - bClosed
    return new Date(alertTime(b)).getTime() - new Date(alertTime(a)).getTime()
  })
}

/** 최근 `days`일(오늘 포함, 한국 시간)에 일어난 알림. */
export function alertsInLastDays<T extends AlertRow>(list: T[], days: number, now: Date): T[] {
  const firstDay = kstDayNumber(now) - (days - 1)
  return list.filter((alert) => kstDayNumber(alertTime(alert)) >= firstDay)
}

export type DailyBucket<T> = {
  /** 그 날의 정오 (한국 시간). 표시용. */
  date: string
  alerts: T[]
}

/** 최근 `days`일을 날짜별로 나눈다 (오래된 날부터, 알림이 없는 날도 넣는다). */
export function alertsByDay<T extends AlertRow>(list: T[], days: number, now: Date): DailyBucket<T>[] {
  const firstDay = kstDayNumber(now) - (days - 1)
  const buckets: DailyBucket<T>[] = Array.from({ length: days }, (_, index) => ({
    date: new Date(kstDayStart(firstDay + index).getTime() + 12 * 60 * 60 * 1000).toISOString(),
    alerts: [],
  }))
  for (const alert of list) {
    const index = kstDayNumber(alertTime(alert)) - firstDay
    if (index >= 0 && index < days) buckets[index].alerts.push(alert)
  }
  return buckets
}

/** 중앙값. 값이 없으면 null. */
export function median(values: number[]): number | null {
  if (values.length === 0) return null
  const sorted = values.slice().sort((a, b) => a - b)
  const middle = Math.floor(sorted.length / 2)
  return sorted.length % 2 === 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

/** 보호자가 확인한 알림의 "확인까지" 중앙값(분). 확인된 알림이 없으면 null. */
export function medianGuardianAckMinutes(list: AlertWithActions[]): number | null {
  return median(
    list.map(guardianAckMinutes).filter((value): value is number => value !== null),
  )
}

/** 보호자가 `minutes`분 안에 확인한 알림 수. */
export function guardianAckWithin(list: AlertWithActions[], minutes: number): number {
  return list.filter((alert) => {
    const taken = guardianAckMinutes(alert)
    return taken !== null && taken <= minutes
  }).length
}

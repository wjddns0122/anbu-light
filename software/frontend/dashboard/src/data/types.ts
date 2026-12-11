// 화면에서 쓰는 데이터 모양. 지금은 software/frontend/mock/data.json 기준이며
// 서버–앱 약속(I3)이 정해지면 그에 맞춰 고친다.

/** 가구 상태 (PRD 8장 공통 용어). 배열 순서가 대시보드 정렬 순서다. */
export const HOUSEHOLD_STATUSES = [
  'emergency',
  'alert',
  'offline',
  'checking',
  'normal',
] as const

export type HouseholdStatus = (typeof HOUSEHOLD_STATUSES)[number]

export type Household = {
  id: string
  /** 별칭만 쓴다 (실제 이름·주소 금지). */
  alias: string
  device_id: string
  status: HouseholdStatus
  last_seen_at: string
  env: { temp_c: number; humidity: number; at: string }
  last_motion_at: string
  open_alert_id: string | null
  guardians: { name: string; phone: string }[]
}

export type AlertKind =
  | 'emergency'
  | 'no_response'
  | 'temp_high'
  | 'temp_low'
  | 'offline'

export type AlertStage = 'guardian' | 'agency'

export type AlertState = 'open' | 'acknowledged' | 'visit_requested' | 'closed'

export type CloseReason =
  | 'normal'
  | 'outing'
  | 'hospital'
  | 'ems'
  | 'device_issue'
  | 'false_alarm'

export type AlertAction = {
  at: string
  by: string
  type: string
  reason?: CloseReason
}

export type Alert = {
  id: string
  household_id: string
  kind: AlertKind
  stage: AlertStage
  state: AlertState
  created_at: string
  closed_at?: string
  close_reason?: CloseReason
  actions: AlertAction[]
}

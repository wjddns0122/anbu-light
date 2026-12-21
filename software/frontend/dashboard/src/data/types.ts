// 서버와 화면이 같이 쓰는 값의 종류 (PRD 8장 공통 용어, 서버–앱 약속 I3).
// 서버가 주는 행의 모양은 db.ts에 있다.

/** 가구 상태 (PRD 8장 공통 용어). 배열 순서가 대시보드 정렬 순서다. */
export const HOUSEHOLD_STATUSES = [
  'emergency',
  'alert',
  'offline',
  'checking',
  'normal',
] as const

export type HouseholdStatus = (typeof HOUSEHOLD_STATUSES)[number]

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

// 서버가 주는 행의 모양 (서버–앱 약속 I3: software/backend/docs/I3_조회_제안.md).
// 열 이름은 DB 그대로다. 기준은 software/backend/supabase/migrations/ 이고,
// `supabase gen types`를 쓸 수 있게 되면 이 파일을 만든 형으로 바꿔도 된다 (I3 1절 1번).
// 시각은 ISO 8601 문자열로 오며 UTC일 수 있다. 화면에서 한국 시간으로 바꿔 보인다.
import type { AlertKind, AlertStage, AlertState, CloseReason, HouseholdStatus } from './types.ts'

/** 가구 상태 뷰 `household_status` (I3 3절). 가구마다 한 행. */
export type HouseholdStatusRow = {
  household_id: string
  /** 별칭만 쓴다 (실제 이름·주소 금지). */
  alias: string
  agency_name: string | null
  staff_count: number
  status: HouseholdStatus
  /** 정렬 순서 1~5 (PRD 8장). */
  status_rank: number
  /** 서버가 이 가구의 값을 마지막으로 계산한 시각. 기기가 없으면 null. */
  status_at: string | null
  /** 대표 알림. 열린 알림이 없으면 open_alert_* 가 모두 null. */
  open_alert_id: string | null
  open_alert_kind: AlertKind | null
  open_alert_stage: AlertStage | null
  open_alert_state: Exclude<AlertState, 'closed'> | null
  open_alert_created_at: string | null
  open_alert_occurred_at: string | null
  open_alert_test_mode: boolean | null
  open_alert_count: number
  /** 열린 알림 가운데 기관 단계 알림 수. 0보다 크면 "위험"으로 보인다 (I3 10절 12번). */
  agency_alert_count: number
  /** 기기가 없으면 null이고, 이때 아래 기기 열도 모두 null이다. */
  device_id: string | null
  last_seen_at: string | null
  last_motion_at: string | null
  temp_c: number | null
  humidity: number | null
  env_at: string | null
  /** 흉내 온도(시험 명령)인지. */
  env_simulated: boolean | null
  /** 확인 중이면 시작 시각. */
  check_started_at: string | null
  ask_count: number | null
  /** 온습도 센서 오류가 이어지고 있으면 그 시작 시각. */
  sensor_error_at: string | null
}

/** 기기 상태 표 `device_status` (I3 4절). 서버가 1분마다 채운다. */
export type DeviceStatusRow = {
  device_id: string
  household_id: string | null
  last_seen_at: string | null
  last_motion_at: string | null
  temp_c: number | null
  humidity: number | null
  env_at: string | null
  env_simulated: boolean | null
  sensor_error_at: string | null
  check_started_at: string | null
  ask_times: string[]
  /** 펌웨어 버전. */
  fw: string | null
  test_mode: boolean | null
  updated_at: string
  /** 활동 집계(A1)가 마지막으로 성공한 시각. null이면 "집계 전". */
  activity_at: string | null
}

/** 끊김 기록 `device_offline_spans` (I3 4절). 서버가 받은 시각 기준. */
export type DeviceOfflineSpanRow = {
  id: number
  device_id: string
  household_id: string
  /** 끊기기 전 마지막으로 받은 시각. */
  started_at: string
  /** 아직 끊겨 있으면 null. */
  ended_at: string | null
  test_mode: boolean
}

/** 기기 표 `devices` 가운데 앱에 열린 열. */
export type DeviceRow = {
  device_id: string
  household_id: string | null
  created_at: string
}

/** 알림 표 `alerts` (I3 5절). */
export type AlertRow = {
  id: string
  /** 화면에 보이는 짧은 번호 (#103). */
  alert_no: number
  household_id: string
  device_id: string | null
  kind: AlertKind
  stage: AlertStage
  state: AlertState
  test_mode: boolean
  /** 기기가 적은 발생 시각. 없을 수 있다. offline 알림은 끊기기 전 마지막 수신 시각. */
  occurred_at: string | null
  /** 서버가 받은 시각. */
  created_at: string
  /** 알림을 만들 때의 마지막 움직임 시각. */
  last_motion_at: string | null
  /** 무응답: 그 확인의 시작 시각. offline: 확인 중에 끊겼으면 그 확인의 시작 시각. */
  check_started_at: string | null
  closed_at: string | null
  close_reason: CloseReason | null
}

export type MemberRole = 'guardian' | 'staff'

/** 처리 기록의 종류 (I3 5절 표). */
export type AlertActionType =
  | 'notified_guardian'
  | 'notified_agency'
  | 'acknowledged'
  | 'visit_requested'
  | 'closed'
  | 'visit_result'
  | 'emergency_repeated'
  | 'temp_normal'
  | 'check_ok_late'
  | 'reconnected'

/** 처리 기록 `alert_actions`와 그 사람 (I3 5절). */
export type AlertActionRow = {
  /** 사람 기록인지 시스템 기록인지. member_id가 비었는지로 가르지 않는다. */
  actor: 'member' | 'system'
  type: AlertActionType
  created_at: string
  /** 사람 기록인데 null이면 "삭제된 사용자". */
  member_id: string | null
  /** member_id가 있는데 null이면 "이전 구성원" (지금은 같은 가구에 없다). */
  member: { display_name: string | null; role: MemberRole } | null
}

/** 알림과 처리 기록 (처리 기록은 시각 순). */
export type AlertWithActions = AlertRow & { alert_actions: AlertActionRow[] }

/** 방문해서 만난 사람. */
export type MetWith = 'self' | 'family' | 'neighbor' | 'none'

/** 방문 결과 `visit_results` (I3 5절). */
export type VisitResultRow = {
  alert_id: string
  member_id: string | null
  visited_at: string
  met_with: MetWith
  /** 담당자가 고른 종료 사유. */
  reason: CloseReason
  memo: string | null
  notify_guardian: boolean
  created_at: string
}

/** 시간대별 활동 `hourly_activity` (I3 7절, A1 설계 3.1절). 기록이 없는 시간은 행이 없다. */
export type HourlyActivityRow = {
  household_id: string
  /** KST 정시가 시작되는 순간. */
  hour: string
  /** 실제 모드 움직임 감지 횟수. */
  motion: number
  /** 온도 [최저, 평균, 최고]. 쓸 기록이 없으면 null (0과 다르다). */
  temp: [number, number, number] | null
  /** 습도 [최저, 평균, 최고]. */
  hum: [number, number, number] | null
  /** 기록이 빠짐없이 도착한 분 (0~60). */
  covered_min: number
  /** 통계에서 뺀 시험 모드 기록 수. */
  test_n: number
  last_motion_at: string | null
  /** 실제 모드 기록이 있는 5분 칸 비트 (비트 i = 정시 + 5i분). */
  alive_slots: number
  /** 빠진 기록이 있을 수 있는 5분 칸 비트. */
  lost_slots: number
}

/** 기기 배정 구간 `device_assignments` 가운데 앱에 열린 열. [valid_from, valid_to) 반열림. */
export type DeviceAssignmentRow = {
  household_id: string
  valid_from: string
  /** 지금 배정이면 null. */
  valid_to: string | null
}

/** 구성원 `members`. */
export type MemberRow = {
  id: string
  role: MemberRole
  /** 화면에 보일 이름. 실명 대신 별칭을 쓴다 (I3 10절 1번). */
  display_name: string | null
}

/** 가구의 보호자와 연락처. 연락처는 읽을 권한이 있을 때만 온다 (I3 10절 1번). */
export type Guardian = {
  member_id: string
  display_name: string | null
  phone: string | null
}

/**
 * 가구의 생활 시간 설정 (생활 시간 약속 B14). 기본값까지 채운 뷰 `household_settings_effective`,
 * 없으면 표 `household_settings`에서 읽는다. 행이 없는 가구는 기본값이다 (`life-settings.ts`).
 */
export type HouseholdSettingsRow = {
  household_id: string
  /** 주무시기 시작 "22:00:00" (한국 시간, 10분 단위). */
  night_from: string
  /** 주무시기 끝 "07:00:00". 시작보다 이르면 자정을 넘긴다. */
  night_to: string
  /** 낮에 움직임이 없으면 몇 분 뒤 여쭤볼지 (240·360·480·720). */
  idle_limit_min: number
  /** 외출·부재 끝 시각. null이면 부재 없음 (지난 시각이어도 부재 없음). */
  away_until: string | null
  /** 마지막으로 바꾼 시각. 아무도 바꾸지 않았으면(기본값) null. */
  updated_at: string | null
  /** 바꾼 구성원. 그 사용자가 지워졌으면 null. */
  updated_by: string | null
}

/** 생활 시간 저장 (`update_household_settings`). */
export type HouseholdSettingsInput = {
  householdId: string
  /** "23:00" (한국 시간, 10분 단위). */
  nightFrom: string
  nightTo: string
  idleLimitMin: number
  /** 오프셋을 붙인 ISO 8601 문자열. null이면 부재 없음. */
  awayUntil: string | null
}

/** 방문 결과 입력 (`submit_visit_result`, I3 6절). */
export type VisitResultInput = {
  alertId: string
  reason: CloseReason
  /** 오프셋을 붙인 ISO 8601 문자열 (I3 1절 2번). */
  visitedAt: string
  metWith: MetWith
  memo: string
  notifyGuardian: boolean
}

// 알림의 종류·단계·상태·종료 사유를 화면에 보여 줄 때 쓰는 이름.
// 종료 사유는 PRD 5장(정상, 외출, 병원, 119 이송, 기기 문제, 오작동), 나머지는 확정 디자인의 표기를 따른다.
import type { IconName } from '../components/icons.ts'
import type { AlertKind, AlertStage, AlertState, CloseReason } from './types.ts'

/** 알림 종류 (표·필터에 나오는 순서). */
export const ALERT_KINDS: readonly AlertKind[] = [
  'emergency',
  'no_response',
  'temp_high',
  'temp_low',
  'offline',
]

export const ALERT_KIND_LABEL: Record<AlertKind, string> = {
  emergency: '비상 버튼',
  no_response: '대답 없음',
  temp_high: '온도 높음',
  temp_low: '온도 낮음',
  offline: '연결 끊김',
}

/** 알림 종류 아이콘. 색만으로 구분하지 않도록 글자와 함께 쓴다. */
export const ALERT_KIND_ICON: Record<AlertKind, IconName> = {
  emergency: 'siren',
  no_response: 'triangle-alert',
  temp_high: 'triangle-alert',
  temp_low: 'triangle-alert',
  offline: 'wifi-off',
}

export const ALERT_STAGE_LABEL: Record<AlertStage, string> = {
  guardian: '보호자 단계',
  agency: '기관 단계',
}

/** 알림 상태 (처리 순서). */
export const ALERT_STATES: readonly AlertState[] = [
  'open',
  'acknowledged',
  'visit_requested',
  'closed',
]

/**
 * 상태값만 알 때 쓰는 이름. `acknowledged`는 누가 확인했는지 상태값만으로는 알 수 없어 "확인됨"이라고 쓴다.
 * 알림 하나를 보일 때는 `alertStateLabel(alert)`(보호자 확인 · 담당자 확인)을 쓴다 (I3 5절).
 */
export const ALERT_STATE_LABEL: Record<AlertState, string> = {
  open: '진행 중',
  acknowledged: '확인됨',
  visit_requested: '방문 요청',
  closed: '종료',
}

export const ALERT_STATE_ICON: Record<AlertState, IconName> = {
  open: 'clock',
  acknowledged: 'user-round',
  visit_requested: 'house',
  closed: 'check',
}

/** 종료 사유 (PRD 5장 순서). */
export const CLOSE_REASONS: readonly CloseReason[] = [
  'normal',
  'outing',
  'hospital',
  'ems',
  'device_issue',
  'false_alarm',
]

export const CLOSE_REASON_LABEL: Record<CloseReason, string> = {
  normal: '정상',
  outing: '외출',
  hospital: '병원',
  ems: '119 이송',
  device_issue: '기기 문제',
  false_alarm: '오작동',
}

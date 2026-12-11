import type { IconName } from '../components/icons.ts'
import type { HouseholdStatus } from './types.ts'

/** 상태 이름 (화면 표시). */
export const STATUS_LABEL: Record<HouseholdStatus, string> = {
  emergency: '비상',
  alert: '알림',
  offline: '연결 끊김',
  checking: '확인 중',
  normal: '정상',
}

/** 상태 아이콘. 색만으로 구분하지 않도록 글자와 함께 쓴다. */
export const STATUS_ICON: Record<HouseholdStatus, IconName> = {
  emergency: 'siren',
  alert: 'triangle-alert',
  offline: 'wifi-off',
  checking: 'hourglass',
  normal: 'circle-check',
}

/** 차트(분포 원형 등)에서 쓰는 상태 색. */
export const STATUS_CHART_COLOR: Record<HouseholdStatus, string> = {
  emergency: 'var(--red-600)',
  alert: 'var(--amber-500)',
  offline: 'var(--zinc-400)',
  checking: 'var(--blue-500)',
  normal: 'var(--green-600)',
}

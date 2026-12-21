import {
  ALERT_KIND_ICON,
  ALERT_KIND_LABEL,
  ALERT_STATE_ICON,
  ALERT_STATE_LABEL,
} from '../data/alert-labels.ts'
import type { AlertKind, AlertState } from '../data/types.ts'
import Icon from './Icon.tsx'
import './AlertBadges.css'

/** 알림 종류 배지 (비상 버튼, 대답 없음, 온도, 연결 끊김). 색 + 글자 + 아이콘. */
export function AlertKindBadge({ kind }: { kind: AlertKind }) {
  return (
    <span className={`alert-kind-badge alert-kind-badge--${kind}`}>
      <Icon name={ALERT_KIND_ICON[kind]} size={12} />
      {ALERT_KIND_LABEL[kind]}
    </span>
  )
}

type AlertStateBadgeProps = {
  state: AlertState
  /**
   * 배지에 쓸 이름. `acknowledged`는 누가 확인했는지에 따라 달라서(보호자 확인 · 담당자 확인)
   * `alertStateLabel(alert)`의 값을 넘긴다. 없으면 상태의 기본 이름.
   */
  label?: string
}

/** 알림 처리 상태 배지 (진행 중, 보호자 확인, 방문 요청, 종료). 테두리만 있는 모양. */
export function AlertStateBadge({ state, label }: AlertStateBadgeProps) {
  return (
    <span className={`alert-state-badge alert-state-badge--${state}`}>
      <Icon name={ALERT_STATE_ICON[state]} size={12} />
      {label ?? ALERT_STATE_LABEL[state]}
    </span>
  )
}

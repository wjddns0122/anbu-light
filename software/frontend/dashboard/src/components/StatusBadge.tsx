import { STATUS_ICON, STATUS_LABEL } from '../data/status.ts'
import type { HouseholdStatus } from '../data/types.ts'
import Icon from './Icon.tsx'
import './StatusBadge.css'

type StatusBadgeProps = {
  status: HouseholdStatus
}

/** 가구 상태 배지 (PRD 8장 공통 용어). 색 + 글자 + 아이콘. */
function StatusBadge({ status }: StatusBadgeProps) {
  return (
    <span className={`status-badge status-badge--${status}`}>
      <Icon name={STATUS_ICON[status]} size={14} />
      {STATUS_LABEL[status]}
    </span>
  )
}

export default StatusBadge

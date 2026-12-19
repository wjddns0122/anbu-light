import type { ReactNode } from 'react'
import { Card } from './Card.tsx'
import Icon from './Icon.tsx'
import type { IconName } from './icons.ts'
import './SummaryCard.css'

type SummaryRowProps = {
  children: ReactNode
}

/** 요약 카드를 한 줄에 같은 너비로 놓는다. */
export function SummaryRow({ children }: SummaryRowProps) {
  return <div className="summary-row">{children}</div>
}

type SummaryCardProps = {
  label: string
  icon: IconName
  value: string
  note: string
  /** 값 글자를 굵게 (디자인이 화면마다 다르다: D2·D6은 보통, D5·D7은 굵게). */
  bold?: boolean
  /** 값 글자색. ok = 초록(정상), off = 회색(끊김). */
  tone?: 'ok' | 'off'
  /** 설명 아래에 두는 것 (작은 추이선 등). */
  children?: ReactNode
}

/** 화면 위쪽 요약 카드: 이름 + 아이콘, 큰 값, 설명. */
export function SummaryCard({ label, icon, value, note, bold, tone, children }: SummaryCardProps) {
  const valueClass = [
    'summary-card-value',
    bold ? 'summary-card-value--bold' : '',
    tone ? `summary-card-value--${tone}` : '',
  ]
    .filter(Boolean)
    .join(' ')

  return (
    <Card className="summary-card" gap={6}>
      <div className="summary-card-head">
        <h2>{label}</h2>
        <Icon name={icon} size={16} />
      </div>
      <p className={valueClass}>{value}</p>
      <p className="summary-card-note">{note}</p>
      {children}
    </Card>
  )
}

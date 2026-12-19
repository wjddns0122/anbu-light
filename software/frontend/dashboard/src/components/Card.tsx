import type { ReactNode } from 'react'
import './Card.css'

type CardProps = {
  children: ReactNode
  className?: string
  /** 카드 안 요소 사이 간격(px). 기본 12. */
  gap?: number
}

/** 흰 바탕 + 테두리 + 둥근 모서리(12px) 카드. */
export function Card({ children, className, gap = 12 }: CardProps) {
  return (
    <section className={className ? `card ${className}` : 'card'} style={{ gap }}>
      {children}
    </section>
  )
}

type CardHeaderProps = {
  title: string
  description?: string
  /** 제목 오른쪽에 두는 것 (범례, 버튼 등). */
  children?: ReactNode
}

/** 카드 제목(15px 굵게) + 설명(12px 흐리게). */
export function CardHeader({ title, description, children }: CardHeaderProps) {
  return (
    <div className="card-header">
      <div className="card-header-text">
        <h2 className="card-title">{title}</h2>
        {description ? <p className="card-description">{description}</p> : null}
      </div>
      {children}
    </div>
  )
}

type LegendItemProps = {
  color: string
  label: string
  /** 오른쪽 끝에 두는 값 (없으면 생략). */
  value?: ReactNode
}

/** 차트 범례 한 줄: 색 네모 + 이름 (+ 값). */
export function LegendItem({ color, label, value }: LegendItemProps) {
  return (
    <div className={value === undefined ? 'legend-item' : 'legend-item legend-item--wide'}>
      <span className="legend-swatch" style={{ background: color }} />
      <span className="legend-label">{label}</span>
      {value === undefined ? null : <span className="legend-value">{value}</span>}
    </div>
  )
}

import type { CSSProperties } from 'react'
import './DailyStackedBars.css'

export type StackSeries = {
  /** counts에서 값을 읽을 키. */
  key: string
  /** 범례·설명에 쓰는 이름. */
  label: string
  color: string
}

export type StackDay = {
  /** 막대 설명에 쓰는 날짜 글자 (예: "12.30"). */
  label: string
  counts: Record<string, number>
}

type DailyStackedBarsProps = {
  /** 날짜순 (왼쪽이 가장 오래된 날). */
  days: StackDay[]
  /** 아래에서 위로 쌓는 순서. */
  series: StackSeries[]
  /** 아래 축에 고르게 놓을 글자 (보통 5개). */
  axisLabels: string[]
  /** 화면 읽기 도구용 설명. */
  summary: string
  height?: number
}

/** 쌓인 막대 위쪽에 남기는 여백(px)과 막대 아래 여백(px), 조각 사이 간격(px). */
const TOP_SPACE = 8
const BOTTOM_SPACE = 2
const SEGMENT_GAP = 2
/** 하루 건수가 적어도 막대가 너무 커지지 않게 하는 최소 눈금. */
const MIN_SCALE = 3

/**
 * 날짜별 건수를 종류별로 쌓아 보여 주는 막대 (일별 알림).
 * 가로 눈금 3줄 + 아래 축 글자. 건수가 0인 날은 비운다.
 */
function DailyStackedBars({
  days,
  series,
  axisLabels,
  summary,
  height = 110,
}: DailyStackedBarsProps) {
  const totals = days.map((day) =>
    series.reduce((sum, item) => sum + (day.counts[item.key] ?? 0), 0),
  )
  const scale = Math.max(MIN_SCALE, ...totals)
  // 한 건의 높이. 가장 많은 날이 위 여백까지 꽉 차도록 맞춘다.
  const unit = (height - TOP_SPACE - BOTTOM_SPACE + SEGMENT_GAP) / scale - SEGMENT_GAP
  const plotStyle = {
    height,
    '--day-gap': days.length > 45 ? '1px' : '3px',
  } as CSSProperties

  return (
    <figure className="daily-bars" role="img" aria-label={summary}>
      <div className="daily-bars-plot" style={plotStyle}>
        {days.map((day) => (
          <div key={day.label} className="daily-bars-day">
            {series.map((item) => {
              const count = day.counts[item.key] ?? 0
              if (count === 0) return null
              return (
                <span
                  key={item.key}
                  className="daily-bars-segment"
                  title={`${day.label} ${item.label} ${count}건`}
                  style={{
                    height: count * unit + (count - 1) * SEGMENT_GAP,
                    background: item.color,
                  }}
                />
              )
            })}
          </div>
        ))}
      </div>
      <div className="daily-bars-axis" aria-hidden="true">
        {axisLabels.map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </figure>
  )
}

export default DailyStackedBars

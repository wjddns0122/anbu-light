import type { ReactNode } from 'react'
import { Pie, PieChart } from 'recharts'
import './RingChart.css'

export type RingSlice = {
  name: string
  value: number
  /** 조각 색 (CSS 색 또는 var()). */
  fill: string
}

type RingChartProps = {
  slices: RingSlice[]
  /** 지름(px). */
  size: number
  /** 고리 두께(px). */
  thickness: number
  /** 조각 사이 틈(도). 0이면 붙여 그린다 (비율 고리). */
  gapAngle?: number
  /** 가운데에 두는 글자. */
  children?: ReactNode
  /** 화면 읽기 도구용 설명 (값까지 풀어 쓴다). */
  summary: string
}

/**
 * 끝이 반듯한 고리 차트. 12시 방향에서 시계 방향으로 그린다.
 * 조각 여러 개(종류별 건수)에도, 두 조각(비율 + 나머지)에도 쓴다.
 */
function RingChart({ slices, size, thickness, gapAngle = 0, children, summary }: RingChartProps) {
  const visible = slices.filter((slice) => slice.value > 0)

  return (
    <div
      className="ring-chart"
      style={{ width: size, height: size }}
      role="img"
      aria-label={summary}
    >
      <PieChart width={size} height={size} margin={{ top: 0, right: 0, bottom: 0, left: 0 }}>
        <Pie
          data={visible}
          dataKey="value"
          nameKey="name"
          cx="50%"
          cy="50%"
          innerRadius={size / 2 - thickness}
          outerRadius={size / 2}
          startAngle={90}
          endAngle={-270}
          paddingAngle={visible.length > 1 ? gapAngle : 0}
          stroke="none"
          isAnimationActive={false}
        />
      </PieChart>
      {children ? <div className="ring-chart-center">{children}</div> : null}
    </div>
  )
}

export default RingChart

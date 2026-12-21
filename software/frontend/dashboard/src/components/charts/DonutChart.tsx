import type { ReactNode } from 'react'
import { Pie, PieChart } from 'recharts'
import './charts.css'

export type DonutSlice = {
  name: string
  value: number
  /** 조각 색 (CSS 색 또는 var()). */
  fill: string
}

type DonutChartProps = {
  slices: DonutSlice[]
  /** 가운데에 두는 글자. */
  children?: ReactNode
  /** 화면 읽기 도구용 설명. */
  summary: string
  size?: number
}

/** 가운데가 빈 원형 차트. 12시 방향에서 시계 방향으로 그린다. */
function DonutChart({ slices, children, summary, size = 128 }: DonutChartProps) {
  const visible = slices.filter((slice) => slice.value > 0)

  return (
    <div
      className="donut-chart"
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
          innerRadius={size * 0.3125}
          outerRadius={size / 2}
          startAngle={90}
          endAngle={-270}
          paddingAngle={visible.length > 1 ? 4 : 0}
          cornerRadius={4}
          stroke="none"
          isAnimationActive={false}
        />
      </PieChart>
      {children ? <div className="donut-chart-center">{children}</div> : null}
    </div>
  )
}

export default DonutChart

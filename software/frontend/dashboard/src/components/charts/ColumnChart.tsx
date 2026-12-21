import './ColumnChart.css'

export type ColumnChartItem = {
  /** 막대 아래에 쓰는 글자 (예: 월, 화). */
  label: string
  value: number
}

type ColumnChartProps = {
  items: ColumnChartItem[]
  /** 막대 색 (CSS 색 또는 var()). */
  color?: string
  /** 화면 읽기 도구용 설명 (값까지 풀어 쓴다). */
  summary: string
  height?: number
}

/** 세로 막대 차트 + 가로 눈금 4줄 + 막대 아래 글자. 가장 큰 막대가 높이의 3/4까지 온다. */
function ColumnChart({ items, color = 'var(--chart-1)', summary, height = 140 }: ColumnChartProps) {
  const dataMax = Math.max(0, ...items.map((item) => item.value))
  const axisMax = Math.max(1, Math.ceil(dataMax / 0.75))

  return (
    <figure className="column-chart" role="img" aria-label={summary}>
      <div className="column-chart-plot" style={{ height }} aria-hidden="true">
        {items.map((item) => (
          <span
            key={item.label}
            className="column-chart-bar"
            style={{ height: `${(item.value / axisMax) * 100}%`, background: color }}
          />
        ))}
      </div>
      <div className="column-chart-axis" aria-hidden="true">
        {items.map((item) => (
          <span key={item.label}>{item.label}</span>
        ))}
      </div>
    </figure>
  )
}

export default ColumnChart

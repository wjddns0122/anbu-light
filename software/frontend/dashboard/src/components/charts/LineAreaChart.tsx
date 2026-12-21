import { Area, AreaChart, ResponsiveContainer, YAxis } from 'recharts'
import './LineAreaChart.css'

export type LineAreaChartPoint = {
  /** 아래 축에 쓰는 글자 (예: 1주). */
  label: string
  /** 값이 없는 칸은 null (0과 다르다). 그 칸에는 점을 찍지 않고 선도 잇지 않는다. */
  value: number | null
}

type LineAreaChartProps = {
  points: LineAreaChartPoint[]
  /** 선·점·바탕 색 (CSS 색 또는 var()). */
  color?: string
  /** 화면 읽기 도구용 설명 (값까지 풀어 쓴다). */
  summary: string
  height?: number
}

/** 점 위아래로 남기는 여백(px). 점이 눈금 밖으로 잘리지 않게 한다. */
const DOT_ROOM = 3

/** 값마다 점을 찍는 선 + 바탕 차트, 가로 눈금 4줄, 아래 축 글자. 세로축은 0부터다. 값이 없는 칸은 비운다. */
function LineAreaChart({
  points,
  color = 'var(--chart-2)',
  summary,
  height = 140,
}: LineAreaChartProps) {
  const dataMax = Math.max(0, ...points.map((point) => point.value ?? 0))
  // 가장 큰 값보다 조금 큰 4의 배수 (14 → 16).
  const axisMax = Math.max(4, Math.ceil((dataMax * 1.1) / 4) * 4)
  // 0이 바닥에서 DOT_ROOM만큼 위에 오도록 축을 조금 아래로 늘리고, 바탕은 바닥까지 채운다.
  const axisMin = (-axisMax * DOT_ROOM) / (height - DOT_ROOM * 2)

  return (
    <figure className="line-area-chart" role="img" aria-label={summary}>
      <div className="line-area-chart-plot" style={{ height }} aria-hidden="true">
        <ResponsiveContainer width="100%" height="100%">
          <AreaChart data={points} margin={{ top: DOT_ROOM, right: 0, bottom: 0, left: 0 }}>
            <YAxis hide domain={[axisMin, axisMax]} allowDataOverflow />
            <Area
              type="monotone"
              dataKey="value"
              baseValue={axisMin}
              stroke={color}
              strokeWidth={2}
              fill={color}
              fillOpacity={0.22}
              dot={{ r: 3, fill: color, fillOpacity: 1, stroke: 'var(--card)', strokeWidth: 2 }}
              activeDot={false}
              isAnimationActive={false}
            />
          </AreaChart>
        </ResponsiveContainer>
      </div>
      <div className="line-area-chart-axis" aria-hidden="true">
        {points.map((point) => (
          <span key={point.label}>{point.label}</span>
        ))}
      </div>
    </figure>
  )
}

export default LineAreaChart

import { Area, AreaChart, ResponsiveContainer } from 'recharts'

type SparklineProps = {
  values: number[]
  /** 선과 바탕 색 (CSS 색 또는 var()). */
  color: string
  height?: number
}

/** 요약 카드 아래의 작은 추이선 (축·눈금 없음, 장식용). 흐름만 보이게 부드럽게 다듬어 그린다. */
function Sparkline({ values, color, height = 28 }: SparklineProps) {
  const data = values.map((value, index) => ({ index, value }))

  return (
    <div style={{ height }} aria-hidden="true">
      <ResponsiveContainer width="100%" height="100%">
        <AreaChart data={data} margin={{ top: 2, right: 0, bottom: 0, left: 0 }}>
          <Area
            type="basis"
            dataKey="value"
            stroke={color}
            strokeWidth={1.5}
            fill={color}
            fillOpacity={0.25}
            dot={false}
            activeDot={false}
            isAnimationActive={false}
          />
        </AreaChart>
      </ResponsiveContainer>
    </div>
  )
}

export default Sparkline

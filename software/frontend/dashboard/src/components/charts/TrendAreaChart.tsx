import { Area, AreaChart, ResponsiveContainer } from 'recharts'
import './charts.css'

export type TrendSeries = {
  /** data 항목에서 값을 읽을 키. */
  dataKey: string
  /** 화면 읽기 도구용 이름. */
  label: string
  color: string
}

type TrendAreaChartProps = {
  /** 날짜순 값. 각 항목에 series의 dataKey가 숫자로 들어 있어야 한다. */
  data: Record<string, number | string>[]
  series: TrendSeries[]
  /** 아래 축에 고르게 놓을 글자 (보통 5개). */
  axisLabels: string[]
  /** 화면 읽기 도구용 설명. */
  summary: string
  height?: number
}

/**
 * 여러 계열을 겹쳐 그리는 영역 차트 + 가로 눈금 5줄 + 아래 축 글자.
 * 세로축 숫자가 없는 추이용이라 선을 부드럽게 다듬어 그린다 (값을 읽는 용도가 아니다).
 */
function TrendAreaChart({
  data,
  series,
  axisLabels,
  summary,
  height = 110,
}: TrendAreaChartProps) {
  return (
    <figure className="trend-chart" aria-label={summary}>
      <div className="trend-chart-plot" style={{ height }} aria-hidden="true">
        <ResponsiveContainer width="100%" height="100%">
          <AreaChart data={data} margin={{ top: 4, right: 0, bottom: 1, left: 0 }}>
            {series.map((item) => (
              <Area
                key={item.dataKey}
                type="basis"
                dataKey={item.dataKey}
                name={item.label}
                stroke={item.color}
                strokeWidth={1.5}
                fill={item.color}
                fillOpacity={0.2}
                dot={false}
                activeDot={false}
                isAnimationActive={false}
              />
            ))}
          </AreaChart>
        </ResponsiveContainer>
      </div>
      <div className="trend-chart-axis" aria-hidden="true">
        {axisLabels.map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </figure>
  )
}

export default TrendAreaChart

import './charts.css'

type HourBarsProps = {
  /** 시간별 값. 왼쪽이 가장 오래된 시간, 오른쪽이 지금. */
  values: number[]
  /** 막대가 가득 차는 값. */
  max: number
  /** 화면 읽기 도구용 설명. */
  summary: string
  width?: number
  height?: number
}

/** 표 안에 넣는 작은 막대 줄 (24시간 움직임). 값이 0인 시간은 비운다. */
function HourBars({ values, max, summary, width = 300, height = 22 }: HourBarsProps) {
  return (
    <div className="hour-bars" style={{ width, height }} role="img" aria-label={summary}>
      {values.map((value, index) => {
        const barHeight =
          value > 0 ? Math.max(2, Math.round((Math.min(value, max) / max) * height)) : 0
        // 시간 순서가 곧 정체성이라 index를 key로 쓴다.
        return <span key={index} className="hour-bar" style={{ height: barHeight }} />
      })}
    </div>
  )
}

export default HourBars

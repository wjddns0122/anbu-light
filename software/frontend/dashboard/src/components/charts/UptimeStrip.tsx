import './UptimeStrip.css'

/** 한 시간 칸의 연결 상태: 연결 / 늦음 / 끊김. */
export type LinkState = 'up' | 'late' | 'down'

type UptimeStripProps = {
  /** 시간별 상태. 왼쪽이 가장 오래된 시간, 오른쪽이 지금. */
  states: LinkState[]
  /** 화면 읽기 도구용 설명 (색만으로 전하지 않도록 횟수를 글로 적는다). */
  summary: string
  width?: number
  height?: number
}

/** 표 안에 넣는 연결 상태 띠 (1시간에 한 칸). */
function UptimeStrip({ states, summary, width = 168, height = 22 }: UptimeStripProps) {
  return (
    <div className="uptime-strip" style={{ width, height }} role="img" aria-label={summary}>
      {states.map((state, index) => (
        // 시간 순서가 곧 정체성이라 index를 key로 쓴다.
        <span key={index} className={`uptime-cell uptime-cell--${state}`} />
      ))}
    </div>
  )
}

export default UptimeStrip

import './UptimeStrip.css'

/**
 * 한 시간 칸의 연결 상태 (I3 7절 "D7 연결 띠").
 * up = 연결, partial = 일부 끊김, down = 끊김, none = 설치 전 / 기기 없음 (연결을 따질 수 없는 칸).
 */
export type LinkState = 'up' | 'partial' | 'down' | 'none'

export type LinkCell = {
  state: LinkState
  /** 시험 모드에서 생긴 끊김이 걸친 칸. 빗금으로 함께 보인다. */
  test: boolean
}

type UptimeStripProps = {
  /** 시간별 칸. 왼쪽이 가장 오래된 시간, 오른쪽이 지금. */
  cells: LinkCell[]
  /** 화면 읽기 도구용 설명 (색만으로 전하지 않도록 시간 수를 글로 적는다). */
  summary: string
  width?: number
  height?: number
}

type UptimeCellProps = {
  cell: LinkCell
  className?: string
}

/** 연결 띠의 한 칸. 범례에서도 같은 모양을 쓴다. */
export function UptimeCell({ cell, className }: UptimeCellProps) {
  const classes = ['uptime-cell', `uptime-cell--${cell.state}`]
  if (cell.test) classes.push('uptime-cell--test')
  if (className) classes.push(className)
  return <span className={classes.join(' ')} />
}

/** 표 안에 넣는 연결 상태 띠 (1시간에 한 칸). */
function UptimeStrip({ cells, summary, width = 168, height = 22 }: UptimeStripProps) {
  return (
    <div className="uptime-strip" style={{ width, height }} role="img" aria-label={summary}>
      {cells.map((cell, index) => (
        // 시간 순서가 곧 정체성이라 index를 key로 쓴다.
        <UptimeCell key={index} cell={cell} />
      ))}
    </div>
  )
}

export default UptimeStrip

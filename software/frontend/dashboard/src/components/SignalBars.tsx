import './SignalBars.css'

const BAR_HEIGHTS = [5, 8, 11, 14]

type SignalBarsProps = {
  /** 켜진 칸 수 (0~4). */
  level: number
  /** 화면 읽기 도구용 설명. */
  summary: string
}

/** 와이파이 신호 막대 4칸. 한 칸만 켜지면 약한 신호로 보고 색을 바꾼다. */
function SignalBars({ level, summary }: SignalBarsProps) {
  const className = level <= 1 ? 'signal-bars signal-bars--weak' : 'signal-bars'

  return (
    <span className={className} role="img" aria-label={summary}>
      {BAR_HEIGHTS.map((height, index) => (
        <span
          key={height}
          className={index < level ? 'signal-bar signal-bar--on' : 'signal-bar'}
          style={{ height }}
        />
      ))}
    </span>
  )
}

export default SignalBars

import './SplitBar.css'

export type SplitBarSegment = {
  name: string
  value: number
  /** 칸 색 (CSS 색 또는 var()). */
  color: string
}

type SplitBarProps = {
  segments: SplitBarSegment[]
  /** 화면 읽기 도구용 설명 (값까지 풀어 쓴다). */
  summary: string
  height?: number
}

/** 전체를 비율대로 나눈 가로 막대 한 줄 (예: 보호자 단계 10 / 기관 단계 2). */
function SplitBar({ segments, summary, height = 24 }: SplitBarProps) {
  const visible = segments.filter((segment) => segment.value > 0)

  return (
    <div className="split-bar" style={{ height }} role="img" aria-label={summary}>
      {visible.map((segment) => (
        <span
          key={segment.name}
          className="split-bar-segment"
          style={{ flexGrow: segment.value, background: segment.color }}
        />
      ))}
    </div>
  )
}

export default SplitBar

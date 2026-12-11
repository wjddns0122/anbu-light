import './BarList.css'

export type BarListItem = {
  label: string
  value: number
  /** 막대 색 (없으면 기본색). 강조할 항목에만 준다. */
  color?: string
}

type BarListProps = {
  items: BarListItem[]
  /** 목록 이름 (화면 읽기 도구용). */
  label: string
}

/** 이름 · 가로 막대 · 값이 한 줄씩 나오는 목록. 가장 큰 값이 막대 칸을 가득 채운다. */
function BarList({ items, label }: BarListProps) {
  const max = Math.max(1, ...items.map((item) => item.value))

  return (
    <ul className="bar-list" aria-label={label}>
      {items.map((item) => (
        <li key={item.label} className="bar-list-row">
          <span className="bar-list-label">{item.label}</span>
          <span className="bar-list-track" aria-hidden="true">
            <span
              className="bar-list-fill"
              style={{ width: `${(item.value / max) * 100}%`, background: item.color }}
            />
          </span>
          <span className="bar-list-value">{item.value}</span>
        </li>
      ))}
    </ul>
  )
}

export default BarList

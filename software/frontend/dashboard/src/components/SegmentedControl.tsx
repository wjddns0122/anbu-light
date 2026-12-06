import './SegmentedControl.css'

type SegmentedControlProps<T extends string> = {
  /** 화면 읽기 도구용 이름 (예: "기간 선택"). */
  label: string
  options: readonly { value: T; label: string }[]
  value: T
  onChange: (value: T) => void
}

/** 몇 개 중 하나를 고르는 버튼 묶음 (기간 7일 / 30일 / 3개월 등). */
function SegmentedControl<T extends string>({
  label,
  options,
  value,
  onChange,
}: SegmentedControlProps<T>) {
  return (
    <div className="segmented" role="group" aria-label={label}>
      {options.map((option) => (
        <button
          key={option.value}
          type="button"
          className="segmented-option"
          aria-pressed={option.value === value}
          onClick={() => onChange(option.value)}
        >
          {option.label}
        </button>
      ))}
    </div>
  )
}

export default SegmentedControl

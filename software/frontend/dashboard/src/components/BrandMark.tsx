// Figma 「로고 시안」 3. 집 + 빛에서 내려받은 크기별 심볼. 파일은 고치지 않고 그대로 쓴다.
import symbol22 from '../assets/logo/symbol-22.svg'
import symbol33 from '../assets/logo/symbol-33.svg'
import './BrandMark.css'

/** 바탕 한 변(px) → 심볼 파일과 크기 (Figma "작은 크기 32"·"작은 크기 48"). */
const SIZES = {
  32: { src: symbol22, symbol: 22 },
  48: { src: symbol33, symbol: 33 },
} as const

/**
 * 안부등 로고 "집 + 빛" (팀장 결정 D20): 청록 바탕 둥근 네모 안의 흰 집과 호박색 빛.
 * 장식이므로 이름은 옆의 글자("안부등")로 전한다.
 */
function BrandMark({ size }: { size: keyof typeof SIZES }) {
  const { src, symbol } = SIZES[size]
  return (
    <span className={`brand-mark brand-mark--${size}`} aria-hidden="true">
      <img src={src} alt="" width={symbol} height={symbol} />
    </span>
  )
}

export default BrandMark

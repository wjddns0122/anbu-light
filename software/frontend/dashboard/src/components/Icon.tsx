import type { CSSProperties } from 'react'
import { icons, type IconName } from './icons.ts'
import './Icon.css'

type IconProps = {
  name: IconName
  /** 한 변 길이(px). 디자인은 14 또는 16을 쓴다. */
  size?: number
  className?: string
}

/**
 * 아이콘. SVG 파일을 마스크로 써서 글자색(currentColor)을 따라간다.
 * 장식용이므로 뜻은 옆의 글자로 전한다 (색·아이콘만으로 구분하지 않는다).
 */
function Icon({ name, size = 16, className }: IconProps) {
  const style = {
    '--icon-url': `url("${icons[name]}")`,
    width: size,
    height: size,
  } as CSSProperties

  return (
    <span
      className={className ? `icon ${className}` : 'icon'}
      style={style}
      aria-hidden="true"
    />
  )
}

export default Icon

import Icon from './Icon.tsx'
import './EmergencyNotice.css'

/**
 * "위급하면 119" 안내 (PRD F7, 7장 안전). 모든 화면 내용 맨 위에 둔다.
 * 색만으로 구분하지 않도록 아이콘과 글자를 함께 쓴다.
 */
function EmergencyNotice() {
  return (
    <p className="emergency-notice" role="note">
      <Icon name="siren" size={16} />
      <strong>위급하면 119</strong>
      <span>
        안부등은 응급 구조 서비스가 아닙니다. 위급해 보이면 먼저 119에
        전화하세요.
      </span>
    </p>
  )
}

export default EmergencyNotice

/**
 * 모든 화면 아래에 두는 "위급하면 119" 안내 (PRD F7, 7장 안전).
 * 색만으로 구분하지 않도록 아이콘과 글자를 함께 쓴다.
 */
function EmergencyNotice() {
  return (
    <footer className="emergency-notice">
      <svg
        className="emergency-notice-icon"
        viewBox="0 0 24 24"
        width="28"
        height="28"
        aria-hidden="true"
      >
        <rect x="2" y="2" width="20" height="20" rx="4" fill="currentColor" />
        <path d="M10.5 6h3v4.5H18v3h-4.5V18h-3v-4.5H6v-3h4.5z" fill="#fff" />
      </svg>
      <div>
        <strong>위급하면 119</strong>
        <span>이 대시보드는 응급 구조 서비스가 아닙니다.</span>
      </div>
    </footer>
  )
}

export default EmergencyNotice

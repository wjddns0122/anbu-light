import { Link, Outlet, useLocation } from 'react-router-dom'
import Icon from '../components/Icon.tsx'
import type { IconName } from '../components/icons.ts'
import './AppShell.css'

type NavItem = {
  to: string
  label: string
  icon: IconName
  isActive: (pathname: string) => boolean
}

const NAV_ITEMS: NavItem[] = [
  {
    to: '/',
    label: '가구 목록',
    icon: 'house',
    isActive: (pathname) => pathname === '/' || pathname.startsWith('/households'),
  },
  {
    to: '/alerts',
    label: '알림 이력',
    icon: 'bell',
    isActive: (pathname) => pathname.startsWith('/alerts'),
  },
  {
    to: '/stats',
    label: '통계',
    icon: 'chart-column',
    isActive: (pathname) => pathname.startsWith('/stats'),
  },
  {
    to: '/devices',
    label: '기기 관리',
    icon: 'box',
    isActive: (pathname) => pathname.startsWith('/devices'),
  },
]

/** 로그인 뒤 모든 화면의 틀: 왼쪽 사이드바 + 오른쪽 본문. */
function AppShell() {
  const { pathname } = useLocation()

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="sidebar-brand">
          <span className="sidebar-logo">
            <Icon name="bell" size={16} />
          </span>
          <div className="sidebar-brand-text">
            <strong>안부등</strong>
            <span>기관 대시보드</span>
          </div>
        </div>

        <nav className="sidebar-nav" aria-labelledby="sidebar-menu-label">
          <p id="sidebar-menu-label" className="sidebar-section-label">
            메뉴
          </p>
          {NAV_ITEMS.map((item) => {
            const active = item.isActive(pathname)
            return (
              <Link
                key={item.to}
                to={item.to}
                className="sidebar-link"
                aria-current={active ? 'page' : undefined}
              >
                <Icon name={item.icon} size={16} />
                {item.label}
              </Link>
            )
          })}
        </nav>

        {/* PRD D6: 야간·휴일 대응 범위를 화면에 밝힌다. */}
        <div className="sidebar-off-hours" role="note">
          <p className="sidebar-off-hours-title">
            <Icon name="moon" size={14} />
            야간·휴일
          </p>
          <p className="sidebar-off-hours-text">
            기관이 바로 대응하지 않습니다. 보호자 알림과 119 안내까지만 합니다.
          </p>
        </div>

        <div className="sidebar-user">
          <span className="sidebar-avatar">
            <Icon name="user-round" size={16} />
          </span>
          <div className="sidebar-user-text">
            <strong>담당자 1</strong>
            <span>시범 운영 · 노원구</span>
          </div>
        </div>
      </aside>

      <div className="app-main">
        <Outlet />
      </div>
    </div>
  )
}

export default AppShell

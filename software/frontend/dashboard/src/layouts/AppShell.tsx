import { useState } from 'react'
import { Link, Outlet, useLocation } from 'react-router-dom'
import BrandMark from '../components/BrandMark.tsx'
import EmergencyWatcher from '../components/EmergencyWatcher.tsx'
import Icon from '../components/Icon.tsx'
import type { IconName } from '../components/icons.ts'
import { isMockMode } from '../data/api.ts'
import { useAuth, useStaff } from '../data/auth-context.ts'
import { describeError } from '../data/errors.ts'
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
  {
    to: '/briefing',
    label: '브리핑·채팅',
    icon: 'info',
    isActive: (pathname) => pathname.startsWith('/briefing'),
  },
]

/** 로그인 뒤 모든 화면의 틀: 왼쪽 사이드바 + 오른쪽 본문. */
function AppShell() {
  const { pathname } = useLocation()
  const { signOut } = useAuth()
  const staff = useStaff()
  // 로그아웃이 실패하면 세션이 남는다. 로그아웃된 줄 알고 자리를 뜨지 않게 알린다.
  const [logoutProblem, setLogoutProblem] = useState<string | null>(null)

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="sidebar-brand">
          <BrandMark size={32} />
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
            <strong>{staff.display_name ?? '담당자'}</strong>
            <span>시범 운영 · 노원구</span>
          </div>
          <button
            type="button"
            className="sidebar-logout"
            aria-label="로그아웃"
            title="로그아웃"
            onClick={() => {
              setLogoutProblem(null)
              signOut().catch((error: unknown) => setLogoutProblem(describeError(error)))
            }}
          >
            <Icon name="log-out" size={16} />
          </button>
        </div>
        {logoutProblem ? (
          <p className="sidebar-logout-problem" role="alert">
            {logoutProblem} 아직 로그인된 상태예요.
          </p>
        ) : null}
      </aside>

      <div className="app-main">
        {isMockMode ? (
          <p className="mock-banner" role="note">
            <Icon name="info" size={14} />
            서버에 연결하지 않았어요. 지어낸 예시 자료를 보여 주고 있고, 바꾼 내용은 저장되지 않아요.
          </p>
        ) : null}
        <Outlet />
      </div>

      {/* 비상 알림은 어느 화면을 보고 있어도 위에 뜬다 (D8). */}
      <EmergencyWatcher />
    </div>
  )
}

export default AppShell

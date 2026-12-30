import type { ComponentType } from 'react'
import { Navigate, RouterProvider, createBrowserRouter } from 'react-router-dom'
import AppShell from './layouts/AppShell.tsx'
import RequireStaff from './layouts/RequireStaff.tsx'

/** 화면을 처음 열 때 그 화면 코드만 내려받게 한다 (차트가 무거워서 나눈다). */
function page(load: () => Promise<{ default: ComponentType }>) {
  return async () => ({ Component: (await load()).default })
}

// 화면 주소. 로그인만 사이드바 틀 밖에 있고, 나머지는 로그인한 담당자만 본다.
const router = createBrowserRouter([
  {
    path: '/login',
    lazy: page(() => import('./pages/LoginPage.tsx')),
    hydrateFallbackElement: <></>,
  },
  {
    path: '/',
    element: (
      <RequireStaff>
        <AppShell />
      </RequireStaff>
    ),
    hydrateFallbackElement: <></>,
    children: [
      { index: true, lazy: page(() => import('./pages/HouseholdListPage.tsx')) },
      {
        path: 'households/:householdId',
        lazy: page(() => import('./pages/HouseholdDetailPage.tsx')),
      },
      { path: 'alerts', lazy: page(() => import('./pages/AlertHistoryPage.tsx')) },
      { path: 'stats', lazy: page(() => import('./pages/StatsPage.tsx')) },
      { path: 'devices', lazy: page(() => import('./pages/DevicesPage.tsx')) },
      { path: 'briefing', lazy: page(() => import('./pages/BriefingPage.tsx')) },
    ],
  },
  { path: '*', element: <Navigate to="/" replace /> },
])

function App() {
  return <RouterProvider router={router} />
}

export default App

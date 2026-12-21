import type { ReactNode } from 'react'
import { Navigate } from 'react-router-dom'
import { useAuth } from '../data/auth-context.ts'

/** 로그인한 담당자만 안쪽 화면을 본다 (PRD F2). 아니면 로그인 화면으로 보낸다. */
function RequireStaff({ children }: { children: ReactNode }) {
  const { state } = useAuth()

  if (state.status === 'loading') {
    return (
      <p className="auth-checking" role="status">
        로그인 상태를 확인하는 중이에요…
      </p>
    )
  }
  if (state.status === 'signed-out') return <Navigate to="/login" replace />
  return children
}

export default RequireStaff

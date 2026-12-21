import { createContext, useContext } from 'react'
import type { MemberRow } from './db.ts'

export type AuthState =
  /** 로그인했는지 알아보는 중. */
  | { status: 'loading' }
  | { status: 'signed-out' }
  /** 로그인한 담당자. */
  | { status: 'staff'; member: MemberRow }

export type AuthValue = {
  state: AuthState
  /** 로그인하지 못한 까닭 (담당자 계정이 아님 등). 로그인 화면에 보인다. */
  notice: string | null
  sendCode(email: string): Promise<void>
  verifyCode(email: string, code: string): Promise<void>
  signOut(): Promise<void>
}

export const AuthContext = createContext<AuthValue | null>(null)

export function useAuth(): AuthValue {
  const value = useContext(AuthContext)
  if (!value) throw new Error('AuthProvider 안에서만 쓸 수 있습니다.')
  return value
}

/** 로그인한 담당자. 로그인 뒤의 화면(AppShell 아래)에서만 쓴다. */
export function useStaff(): MemberRow {
  const { state } = useAuth()
  if (state.status !== 'staff') throw new Error('로그인한 화면에서만 쓸 수 있습니다.')
  return state.member
}

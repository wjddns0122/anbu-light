import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { auth } from './api.ts'
import { AuthContext, type AuthState, type AuthValue } from './auth-context.ts'
import { AppError, describeError } from './errors.ts'
import { queryClient } from './queries.ts'

const NOT_STAFF = '담당자로 등록된 계정이 아니에요. 기관 관리자에게 확인해 주세요.'

const RETRY_DELAYS_MS = [1000, 3000]

/** 계정 조회. 잠깐의 연결 문제로 로그인이 풀리지 않게 두 번까지 다시 시도한다. */
async function memberWithRetry(userId: string) {
  for (const delay of RETRY_DELAYS_MS) {
    try {
      return await auth.member(userId)
    } catch {
      await new Promise((resolve) => setTimeout(resolve, delay))
    }
  }
  return auth.member(userId)
}

/**
 * 로그인 상태를 지키고 담당자인지 확인한다 (PRD F2, I3 6절).
 * 담당자(`members.role = 'staff'`)가 아니면 들여보내지 않고 로그아웃시킨다.
 */
function AuthProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<AuthState>({ status: 'loading' })
  const [notice, setNotice] = useState<string | null>(null)
  /** 가장 최근의 담당자 확인. 들여보내지 못했으면 그 까닭, 아니면 null로 끝난다. */
  const checkRef = useRef<Promise<string | null>>(Promise.resolve(null))

  useEffect(() => {
    let active = true
    let currentUserId: string | null | undefined

    const unsubscribe = auth.subscribe((userId) => {
      // 토큰만 새로 받은 것이면 (같은 사용자) 다시 확인하지 않는다.
      if (userId === currentUserId) return
      currentUserId = userId

      if (userId === null) {
        // 다음 사람이 앞 사람의 자료를 보지 않게 읽어 둔 것을 지운다.
        queryClient.clear()
        if (active) setState({ status: 'signed-out' })
        return
      }

      checkRef.current = memberWithRetry(userId)
        .then(
          (member) => {
            if (member?.role !== 'staff') {
              void auth.signOut().catch(() => undefined)
              return NOT_STAFF
            }
            if (active && currentUserId === userId) {
              setNotice(null)
              setState({ status: 'staff', member })
            }
            return null
          },
          (error: unknown) => {
            // 계정을 확인하지 못하면 들여보내지 않는다. 다음에 다시 확인한다.
            currentUserId = undefined
            return describeError(error)
          },
        )
        .then((problem) => {
          if (problem !== null && active) {
            setNotice(problem)
            setState({ status: 'signed-out' })
          }
          return problem
        })
    })

    return () => {
      active = false
      unsubscribe()
    }
  }, [])

  const value = useMemo<AuthValue>(
    () => ({
      state,
      notice,
      sendCode: (email) => auth.sendCode(email),
      async verifyCode(email, code) {
        await auth.verifyCode(email, code)
        // 코드가 맞아도 담당자가 아니면 들여보내지 않는다.
        const problem = await checkRef.current
        if (problem !== null) throw new AppError(problem)
      },
      signOut: () => auth.signOut(),
    }),
    [state, notice],
  )

  return <AuthContext value={value}>{children}</AuthContext>
}

export default AuthProvider

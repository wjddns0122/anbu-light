import { useState } from 'react'
import { isAiError } from '../data/ai.ts'
import { useAuth } from '../data/auth-context.ts'
import { describeError } from '../data/errors.ts'
import Icon from './Icon.tsx'
import './AiProblem.css'

type AiProblemProps = {
  error: unknown
  /** 까닭 뒤에 덧붙이는 말. */
  note?: string
  onRetry: () => void
}

/** 브리핑·채팅을 불러오지 못한 까닭과 할 수 있는 일 (다시 시도, 로그인이 풀렸으면 다시 로그인). */
function AiProblem({ error, note, onRetry }: AiProblemProps) {
  const { signOut } = useAuth()
  const [logoutProblem, setLogoutProblem] = useState<string | null>(null)
  const loggedOut = isAiError(error, 'unauthorized')
  // 너무 긴 질문은 그대로 다시 물어도 같은 답이 온다.
  const canRetry = !loggedOut && !isAiError(error, 'question_too_long')

  return (
    <div className="ai-problem">
      <Icon name="triangle-alert" size={16} />
      <p>
        {logoutProblem ?? describeError(error)}
        {note ? ` ${note}` : null}
      </p>
      {loggedOut ? (
        <button
          type="button"
          className="ai-button"
          onClick={() => {
            // 로그아웃되면 로그인 확인(RequireStaff)이 로그인 화면으로 보낸다.
            setLogoutProblem(null)
            signOut().catch((problem: unknown) => setLogoutProblem(describeError(problem)))
          }}
        >
          다시 로그인
        </button>
      ) : null}
      {canRetry ? (
        <button type="button" className="ai-button" onClick={onRetry}>
          <Icon name="refresh-cw" size={14} />
          다시 시도
        </button>
      ) : null}
    </div>
  )
}

export default AiProblem

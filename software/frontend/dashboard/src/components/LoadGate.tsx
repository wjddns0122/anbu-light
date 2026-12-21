import type { ReactNode } from 'react'
import { describeError } from '../data/errors.ts'
import Icon from './Icon.tsx'
import './LoadGate.css'

type QueryLike = {
  data: unknown
  isError: boolean
  error: unknown
  refetch: () => unknown
}

type LoadGateProps = {
  /** 이 화면이 꼭 읽어야 하는 조회들. */
  queries: QueryLike[]
  children: ReactNode
}

/**
 * 조회가 끝나기 전에는 "불러오는 중", 처음부터 실패했으면 까닭과 "다시 시도"를 보이고,
 * 다 읽었으면 내용을 보인다. (한 번 읽은 뒤의 새로 고침 실패는 이전 값을 그대로 둔다.)
 */
function LoadGate({ queries, children }: LoadGateProps) {
  const waiting = queries.filter((query) => query.data === undefined)
  const failed = waiting.find((query) => query.isError)

  if (failed) {
    return (
      <div className="load-gate load-gate--error" role="alert">
        <Icon name="triangle-alert" size={18} />
        <p>{describeError(failed.error)}</p>
        <button
          type="button"
          className="load-gate-retry"
          onClick={() => waiting.forEach((query) => query.refetch())}
        >
          <Icon name="refresh-cw" size={14} />
          다시 시도
        </button>
      </div>
    )
  }

  if (waiting.length > 0) {
    return (
      <div className="load-gate" role="status">
        불러오는 중이에요…
      </div>
    )
  }

  return children
}

export default LoadGate

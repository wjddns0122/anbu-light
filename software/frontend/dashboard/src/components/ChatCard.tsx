import { useId, useRef, useState, type FormEvent } from 'react'
import {
  CALL_119,
  COMMON_QUESTIONS,
  MAX_QUESTION_LENGTH,
  QUESTION_PRIVACY,
  householdQuestions,
  isAiError,
  type ChatResult,
} from '../data/ai.ts'
import { describeError } from '../data/errors.ts'
import { formatRecent } from '../data/format.ts'
import { useNow } from '../data/now.ts'
import { useAskQuestion, useHouseholdStatuses } from '../data/queries.ts'
import AiProblem from './AiProblem.tsx'
import { Card, CardHeader } from './Card.tsx'
import Icon from './Icon.tsx'
import './ChatCard.css'

/** 한 번 묻고 받은 것. 답도 오류도 없으면 기다리는 중이다. */
type Exchange = {
  id: number
  question: string
  result?: ChatResult
  /** 답을 받은 때. */
  answeredAt?: Date
  error?: unknown
}

const isPending = (exchange: Exchange | undefined) =>
  exchange !== undefined && exchange.result === undefined && exchange.error === undefined

type ExchangeViewProps = { exchange: Exchange; now: Date; onRetry: () => void }

function ExchangeView({ exchange, now, onRetry }: ExchangeViewProps) {
  const { question, result, answeredAt, error } = exchange
  return (
    <div className="chat-exchange">
      <p className="chat-question">
        <span className="visually-hidden">질문: </span>
        {question}
      </p>
      {result ? (
        // 답은 받은 순서대로 모두 보인다. 119 안내가 있는 줄은 눈에 띄게 한다.
        <div className="chat-answer">
          {result.answer.map((line, index) =>
            /119에 전화/.test(line) ? (
              <p key={index} className="chat-line-119">
                <Icon name="siren" size={16} />
                {line}
              </p>
            ) : (
              <p key={index}>{line}</p>
            ),
          )}
        </div>
      ) : null}
      {/* 오래 열어 둔 화면의 답이 지금 상태로 읽히지 않게 한다. */}
      {answeredAt ? <p className="chat-time">{formatRecent(answeredAt, now)} 기준</p> : null}
      {error !== undefined ? <AiProblem error={error} note={CALL_119} onRetry={onRetry} /> : null}
      {isPending(exchange) ? <p className="chat-waiting">답을 찾는 중이에요…</p> : null}
    </div>
  )
}

/** 고른 가구를 두고 묻는 단추. 별칭은 담당 가구 목록에서 온다. */
function HouseholdQuestions({ busy, onAsk }: { busy: boolean; onAsk: (question: string) => void }) {
  const query = useHouseholdStatuses()
  const [picked, setPicked] = useState<string | null>(null)
  const selectId = useId()
  const households = query.data

  if (households === undefined) {
    return query.isError ? (
      <p className="chat-hint">
        가구 목록을 읽지 못했어요. {describeError(query.error)}{' '}
        <button type="button" className="ai-button" onClick={() => void query.refetch()}>
          목록 다시 읽기
        </button>
      </p>
    ) : (
      <p className="chat-hint">가구 목록을 불러오는 중이에요…</p>
    )
  }
  if (households.length === 0) {
    return <p className="chat-hint">배정된 가구가 없어요. 기관 관리자에게 배정을 확인해 주세요.</p>
  }

  // 목록은 1분마다 위험한 순서로 바뀐다. 처음 집을 한 번만 정해, 고른 집이 저절로 바뀌지 않게 한다.
  if (picked === null) setPicked(households[0].household_id)
  const household = households.find((row) => row.household_id === picked)
  return (
    <div className="chat-household">
      <label htmlFor={selectId}>가구 고르기</label>
      <select
        id={selectId}
        className="chat-select"
        value={household?.household_id ?? ''}
        onChange={(event) => setPicked(event.target.value)}
      >
        {household ? null : (
          <option value="" disabled>
            가구를 골라 주세요
          </option>
        )}
        {households.map((row) => (
          <option key={row.household_id} value={row.household_id}>
            {row.alias}
          </option>
        ))}
      </select>
      {(household ? householdQuestions(household.alias) : []).map((question, index) => (
        <button
          key={index}
          type="button"
          className="ai-button chat-example"
          aria-disabled={busy}
          onClick={() => onAsk(question)}
        >
          {question}
        </button>
      ))}
    </div>
  )
}

type ChatCardProps = {
  /** 서버가 담당자가 아니라고 했다. 화면이 브리핑과 채팅을 함께 숨긴다. */
  onNotStaff: () => void
}

/** 정해진 질문에 답하는 채팅. 질문 하나만 보내고, 주고받은 것은 이 화면을 떠나면 사라진다. */
function ChatCard({ onNotStaff }: ChatCardProps) {
  const ask = useAskQuestion()
  const now = useNow()
  const [text, setText] = useState('')
  /** 최근 것이 앞에 온다. */
  const [exchanges, setExchanges] = useState<Exchange[]>([])
  const nextId = useRef(1)
  const inputRef = useRef<HTMLInputElement>(null)
  const ids = useId()

  const [latest, ...earlier] = exchanges
  const busy = isPending(latest)
  const length = text.trim().length
  const tooLong = length > MAX_QUESTION_LENGTH

  /** 묻기 시작했으면 true. `failed`는 다시 묻는 실패한 질문으로, 새 질문이 그 자리를 대신한다. */
  function send(question: string, failed?: Exchange): boolean {
    if (busy) return false
    const id = nextId.current
    nextId.current += 1
    const settle = (outcome: Omit<Exchange, 'id' | 'question'>) =>
      setExchanges((list) => list.map((item) => (item.id === id ? { ...item, ...outcome } : item)))
    setExchanges((list) => [{ id, question }, ...list.filter((item) => item !== failed)])
    ask.mutate(question, {
      onSuccess: (result) => settle({ result, answeredAt: new Date() }),
      onError: (error) => {
        settle({ error })
        if (isAiError(error, 'not_staff')) onNotStaff()
      },
    })
    return true
  }

  function submit(event: FormEvent) {
    event.preventDefault()
    if (length === 0 || tooLong) return
    if (send(text.trim())) setText('')
  }

  function retry(exchange: Exchange) {
    // 누른 단추가 사라지므로 초점을 입력 칸으로 옮긴다.
    if (send(exchange.question, exchange)) inputRef.current?.focus()
  }

  return (
    <Card className="chat-card" gap={14}>
      <CardHeader
        title="채팅"
        description="아래 다섯 가지 질문에 답해요. 앞의 대화는 이어지지 않고, 화면을 떠나면 사라져요"
      />

      <p className="chat-119" role="note">
        <Icon name="siren" size={16} />
        {CALL_119}
      </p>

      <div className="chat-examples" role="group" aria-label="바로 물어보기">
        {COMMON_QUESTIONS.map((question) => (
          <button
            key={question}
            type="button"
            className="ai-button chat-example"
            aria-disabled={busy}
            onClick={() => send(question)}
          >
            {question}
          </button>
        ))}
        <HouseholdQuestions busy={busy} onAsk={send} />
      </div>

      <form className="chat-form" onSubmit={submit}>
        <label htmlFor={`${ids}-input`} className="chat-label">
          질문
        </label>
        <div className="chat-input-row">
          <input
            ref={inputRef}
            id={`${ids}-input`}
            className="chat-input"
            type="text"
            autoComplete="off"
            value={text}
            aria-invalid={tooLong}
            aria-describedby={`${ids}-privacy ${ids}-count`}
            onChange={(event) => setText(event.target.value)}
          />
          <button
            type="submit"
            className="ai-button chat-send"
            aria-disabled={busy || length === 0 || tooLong}
          >
            <Icon name="send" size={14} />
            묻기
          </button>
        </div>
        <div className="chat-form-notes">
          <p id={`${ids}-privacy`}>{QUESTION_PRIVACY}</p>
          <p id={`${ids}-count`} className="chat-count">
            {length}/{MAX_QUESTION_LENGTH}자
          </p>
        </div>
        {tooLong ? (
          <p className="chat-too-long" role="alert">
            질문은 {MAX_QUESTION_LENGTH}자까지 쓸 수 있어요. 줄여 주세요.
          </p>
        ) : null}
      </form>

      {/* 답이 오면 화면 읽기 프로그램이 읽는다. 지난 것은 다시 읽지 않게 밖에 둔다. */}
      <div className="chat-latest" aria-live="polite">
        {latest ? (
          <ExchangeView key={latest.id} exchange={latest} now={now} onRetry={() => retry(latest)} />
        ) : null}
      </div>
      {earlier.length > 0 ? (
        <section className="chat-earlier" aria-label="앞서 물은 것">
          {earlier.map((exchange) => (
            <ExchangeView
              key={exchange.id}
              exchange={exchange}
              now={now}
              onRetry={() => retry(exchange)}
            />
          ))}
        </section>
      ) : null}
    </Card>
  )
}

export default ChatCard

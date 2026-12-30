import { useRef } from 'react'
import { Link } from 'react-router-dom'
import {
  isWrittenByAi,
  type BriefingFact,
  type BriefingKind,
  type BriefingResult,
} from '../data/ai.ts'
import { formatRecent } from '../data/format.ts'
import { useNow } from '../data/now.ts'
import type { useBriefing } from '../data/queries.ts'
import AiProblem from './AiProblem.tsx'
import { Card, CardHeader } from './Card.tsx'
import Icon from './Icon.tsx'
import SegmentedControl from './SegmentedControl.tsx'
import './BriefingCard.css'

const KINDS = [
  { value: 'daily', label: '오늘' },
  { value: 'weekly', label: '주간' },
] as const

const KIND_LABEL: Record<BriefingKind, string> = { daily: '오늘', weekly: '주간' }

/** 사실 문장은 "별칭: …"으로 시작한다. 링크를 듣기만 해도 어느 집인지 알 수 있게 별칭을 쓴다. */
function linkLabel(fact: BriefingFact): string {
  const end = fact.text.indexOf(': ')
  return end > 0 ? `가구 상세: ${fact.text.slice(0, end)}` : '가구 상세'
}

/** 요약(있을 때만)과 바로 옆의 notice, 그 아래 사실 문장. 사실 문장은 접거나 줄이지 않는다. */
function BriefingBody({ briefing, noHomes }: { briefing: BriefingResult; noHomes: boolean }) {
  const { summary, facts, notice } = briefing
  const byAi = isWrittenByAi(briefing)

  return (
    <>
      {summary || notice ? (
        <div className="briefing-summary">
          {summary ? (
            <>
              <div className="briefing-summary-head">
                <h3 className="briefing-heading">요약</h3>
                {byAi ? (
                  <>
                    <span className="briefing-ai-tag">AI가 쓴 요약</span>
                    <span className="briefing-ai-note">틀릴 수 있어요. 아래 사실 문장과 함께 봐 주세요.</span>
                  </>
                ) : null}
              </div>
              {summary.map((sentence, index) => (
                <p key={index}>{sentence.text}</p>
              ))}
            </>
          ) : null}
          {notice ? (
            <p className="briefing-notice" role="note">
              <Icon name="triangle-alert" size={16} />
              {notice}
            </p>
          ) : null}
        </div>
      ) : null}

      {noHomes ? (
        <p className="briefing-notice" role="note">
          <Icon name="triangle-alert" size={16} />
          지금 맡은 집이 없습니다. 배정을 확인해 주세요.
        </p>
      ) : null}

      <div className="briefing-facts">
        <h3 className="briefing-heading">사실 문장</h3>
        <ul>
          {facts.map((fact, index) => {
            const startsHome = index > 0 && fact.household_id !== facts[index - 1].household_id
            return (
              <li key={fact.id} className={startsHome ? 'briefing-fact briefing-fact--start' : 'briefing-fact'}>
                <p>{fact.text}</p>
                {fact.household_id !== null ? (
                  <Link
                    className="briefing-fact-link"
                    to={`/households/${fact.household_id}`}
                    aria-label={linkLabel(fact)}
                  >
                    가구 상세
                    <Icon name="chevron-right" size={14} />
                  </Link>
                ) : null}
              </li>
            )
          })}
        </ul>
      </div>
    </>
  )
}

type BriefingCardProps = {
  kind: BriefingKind
  onKindChange: (kind: BriefingKind) => void
  query: ReturnType<typeof useBriefing>
  /** 맡은 가구가 하나도 없다. 서버의 "확인이 필요한 집은 없습니다"가 이상 없음으로 읽히지 않게 알린다. */
  noHomes: boolean
}

/** 오늘·주간 브리핑. 화면을 열 때와 "새로 고침"을 누를 때만 읽는다. */
function BriefingCard({ kind, onKindChange, query, noHomes }: BriefingCardProps) {
  const now = useNow()
  const refreshRef = useRef<HTMLButtonElement>(null)
  const { data, isFetching } = query
  const failed = query.isError && !isFetching
  const readAt = data ? formatRecent(new Date(query.dataUpdatedAt), now) : null

  const readNote = data ? `아래는 ${readAt}에 읽은 내용이에요.` : undefined

  return (
    <Card className="briefing-card" gap={14}>
      <CardHeader title="브리핑" description="맡은 가구의 알림과 기기 상태를 모아 보여 줘요">
        <SegmentedControl label="브리핑 기간" options={KINDS} value={kind} onChange={onKindChange} />
        <button
          ref={refreshRef}
          type="button"
          className="ai-button"
          aria-disabled={isFetching}
          onClick={() => {
            if (!isFetching) void query.refetch()
          }}
        >
          <Icon name="refresh-cw" size={14} />
          새로 고침
        </button>
      </CardHeader>

      <p className="briefing-status" role="status">
        {isFetching
          ? `${KIND_LABEL[kind]} 브리핑을 불러오는 중이에요. 몇 초 걸릴 수 있어요. ${readNote ?? ''}`
          : failed || !data
            ? null
            : `${KIND_LABEL[kind]} 브리핑을 불러왔어요 · ${readAt} 기준 · 저절로 새로 고치지 않아요`}
      </p>

      {failed ? (
        <div role="alert">
          <AiProblem
            error={query.error}
            note={readNote}
            onRetry={() => {
              // 누른 단추가 사라지므로 초점을 새로 고침으로 옮긴다.
              refreshRef.current?.focus()
              void query.refetch()
            }}
          />
        </div>
      ) : null}

      {data ? <BriefingBody briefing={data} noHomes={noHomes} /> : null}
    </Card>
  )
}

export default BriefingCard

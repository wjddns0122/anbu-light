import { useState } from 'react'
import { Link } from 'react-router-dom'
import { AlertKindBadge, AlertStateBadge } from '../components/AlertBadges.tsx'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import LoadGate from '../components/LoadGate.tsx'
import NoteTags from '../components/NoteTags.tsx'
import SegmentedControl from '../components/SegmentedControl.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import DailyStackedBars from '../components/charts/DailyStackedBars.tsx'
import RingChart from '../components/charts/RingChart.tsx'
import {
  ALERT_KINDS,
  ALERT_KIND_LABEL,
  ALERT_STATES,
  ALERT_STATE_LABEL,
  CLOSE_REASONS,
  CLOSE_REASON_LABEL,
} from '../data/alert-labels.ts'
import {
  alertStateLabel,
  alertTime,
  alertsByDay,
  alertsInLastDays,
  firstResponse,
  hasAction,
  isAutoClosed,
  isReconnectedButOpen,
  lastHandlerName,
  medianGuardianAckMinutes,
  realAlerts,
  sortForHistory,
  type AlertResponse,
} from '../data/alert-view.ts'
import type { AlertWithActions } from '../data/db.ts'
import { NO_VALUE, formatAlertNo, formatDateTime, formatMonthDay } from '../data/format.ts'
import type { Note } from '../data/household-view.ts'
import { useNow } from '../data/now.ts'
import { useAlerts, useHouseholdStatuses } from '../data/queries.ts'
import { closeReasonCounts, statsKindOf } from '../data/stats-view.ts'
import type { AlertKind, AlertState } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/DataTable.css'
import './AlertHistoryPage.css'

const PERIODS = [
  { value: '7d', label: '7일', days: 7 },
  { value: '30d', label: '30일', days: 30 },
  { value: '3m', label: '3개월', days: 90 },
] as const

type Period = (typeof PERIODS)[number]['value']

/** 일별 막대의 종류 (아래에서 위로 쌓는 순서이자 범례 순서). */
const DAILY_SERIES = [
  { key: 'emergency', label: '비상', color: 'var(--red-600)' },
  { key: 'no_response', label: '대답 없음', color: 'var(--amber-500)' },
  { key: 'offline', label: '연결 끊김', color: 'var(--zinc-400)' },
  { key: 'temperature', label: '온도', color: 'var(--chart-1)' },
]

/** 종료 사유 고리의 두께(px). 지름 110에 안쪽 반지름 34.4. */
const REASON_RING_THICKNESS = 20.6

/** 볼 수 없는 가구의 알림에 쓰는 이름 (담당이 바뀌면 별칭을 읽지 못한다). */
const UNKNOWN_HOUSEHOLD = '알 수 없는 가구'

type KindFilter = 'all' | AlertKind
type StateFilter = 'all' | AlertState

const KIND_OPTIONS: { value: KindFilter; label: string }[] = [
  { value: 'all', label: '전체' },
  ...ALERT_KINDS.map((kind) => ({ value: kind, label: ALERT_KIND_LABEL[kind] })),
]

// `acknowledged`는 보호자가 확인했을 수도, 담당자만 확인했을 수도 있어서 "확인됨"으로 묶는다 (I3 5절).
const STATE_OPTIONS: { value: StateFilter; label: string }[] = [
  { value: 'all', label: '전체' },
  ...ALERT_STATES.map((state) => ({
    value: state,
    label: state === 'acknowledged' ? '확인됨' : ALERT_STATE_LABEL[state],
  })),
]

/** 요약 카드에 상태별 건수를 적는 순서 (`alertStateLabel`의 이름). */
const STATE_NOTE_ORDER = ['진행 중', '보호자 확인', '담당자 확인', '확인', '방문 요청', '종료']
/** 0건이어도 적는 상태. 나머지는 있을 때만 적는다. */
const STATE_NOTE_ALWAYS = ['진행 중', '보호자 확인', '종료']

const TEST_NOTE: Note = { label: '시험', tone: 'neutral' }
const RECONNECTED_NOTE: Note = { label: '다시 연결됨', tone: 'neutral' }

/** "11분", "2시간", "2시간 5분" */
function formatMinutes(minutes: number): string {
  const rounded = Math.round(minutes)
  if (rounded < 60) return `${rounded}분`
  const hours = Math.floor(rounded / 60)
  const rest = rounded % 60
  return rest === 0 ? `${hours}시간` : `${hours}시간 ${rest}분`
}

/**
 * "확인까지" 칸: 사람이 처음 확인(확인·방문 요청·종료)하기까지 걸린 시간.
 * 보호자가 아닌 사람이 처음 확인했으면 누구인지 함께 적는다 (보호자 확인 시간과 섞이지 않게).
 */
function responseText(response: AlertResponse | null): string {
  if (response === null) return NO_VALUE
  const taken = formatMinutes(response.minutes)
  if (response.by === 'staff') return `${taken} · 담당자`
  if (response.by === 'unknown') return `${taken} · 알 수 없음`
  return taken
}

/** "처리한 사람" 칸. 시스템이 닫았으면 "자동 종료". */
function handlerText(alert: AlertWithActions): string {
  return lastHandlerName(alert) ?? (isAutoClosed(alert) ? '자동 종료' : NO_VALUE)
}

/** 아래 축에 놓을 날짜 5개 (처음, 1/4, 1/2, 3/4, 끝). */
function pickAxisLabels(labels: string[]): string[] {
  const last = labels.length - 1
  return [0, 1, 2, 3, 4].map((step) => labels[Math.floor((last * step) / 4)])
}

type FilterSelectProps<T extends string> = {
  /** 필터 이름 (예: "종류"). 단추에 "종류: 전체"처럼 보인다. */
  name: string
  options: { value: T; label: string }[]
  value: T
  onChange: (value: T) => void
}

/** 단추처럼 보이는 선택 상자. 누르면 브라우저 기본 목록이 열린다. */
function FilterSelect<T extends string>({ name, options, value, onChange }: FilterSelectProps<T>) {
  const current = options.find((option) => option.value === value)
  return (
    <label className="history-filter">
      <span aria-hidden="true">
        {name}: {current?.label}
      </span>
      <Icon name="chevron-right" size={16} />
      <select
        aria-label={name}
        value={value}
        onChange={(event) => onChange(event.target.value as T)}
      >
        {options.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </label>
  )
}

/**
 * D5 알림 이력 (PRD F6). 기간별 집계와 전체 기록 표.
 * 표에는 시험 알림도 "시험"으로 나오고, 위쪽 집계에는 넣지 않는다 (I3 1절 7번).
 */
function AlertHistoryPage() {
  const now = useNow()
  const [period, setPeriod] = useState<Period>('30d')
  const [query, setQuery] = useState('')
  const [kindFilter, setKindFilter] = useState<KindFilter>('all')
  const [stateFilter, setStateFilter] = useState<StateFilter>('all')
  const periodInfo = PERIODS.find((item) => item.value === period) ?? PERIODS[1]

  const alertsQuery = useAlerts()
  const statusQuery = useHouseholdStatuses()
  const allAlerts = alertsQuery.data ?? []
  const aliasOf = new Map(
    (statusQuery.data ?? []).map((household) => [household.household_id, household.alias]),
  )

  // ----- 기간 안의 알림과 집계 (시험 알림 제외) -----
  const periodAlerts = realAlerts(alertsInLastDays(allAlerts, periodInfo.days, now))

  const stateCounts = new Map<string, number>()
  for (const alert of periodAlerts) {
    const label = alertStateLabel(alert)
    stateCounts.set(label, (stateCounts.get(label) ?? 0) + 1)
  }
  const stateNote = STATE_NOTE_ORDER.filter(
    (label) => STATE_NOTE_ALWAYS.includes(label) || (stateCounts.get(label) ?? 0) > 0,
  )
    .map((label) => `${label} ${stateCounts.get(label) ?? 0}`)
    .join(' · ')

  const medianAck = medianGuardianAckMinutes(periodAlerts)
  const visits = periodAlerts.filter(
    (alert) => alert.state === 'visit_requested' || hasAction(alert, 'visit_requested'),
  ).length
  const visitResults = periodAlerts.filter((alert) => hasAction(alert, 'visit_result')).length

  const reasonCounts = closeReasonCounts(periodAlerts)
  const closedCount = periodAlerts.filter((alert) => alert.state === 'closed').length
  const neededHelp = reasonCounts.hospital + reasonCounts.ems
  const reasonNote = CLOSE_REASONS.filter((reason) => reasonCounts[reason] > 0)
    .map((reason) => `${CLOSE_REASON_LABEL[reason]} ${reasonCounts[reason]}`)
    .join(' · ')

  // 종료 사유 원형 차트. 119 이송과 병원은 "사람 도움이 필요했던 알림"으로 묶어 보여 준다.
  const reasonSlices = [
    { name: CLOSE_REASON_LABEL.normal, value: reasonCounts.normal, fill: 'var(--green-600)' },
    { name: CLOSE_REASON_LABEL.outing, value: reasonCounts.outing, fill: 'var(--blue-500)' },
    {
      name: CLOSE_REASON_LABEL.device_issue,
      value: reasonCounts.device_issue,
      fill: 'var(--zinc-400)',
    },
    { name: '119 이송 · 병원', value: neededHelp, fill: 'var(--red-600)' },
    // 오작동은 있을 때만 보여 준다.
    ...(reasonCounts.false_alarm > 0
      ? [
          {
            name: CLOSE_REASON_LABEL.false_alarm,
            value: reasonCounts.false_alarm,
            fill: 'var(--amber-500)',
          },
        ]
      : []),
  ]
  const reasonSummary =
    closedCount === 0
      ? '종료된 알림 없음'
      : reasonSlices.map((slice) => `${slice.name} ${slice.value}건`).join(', ')

  // ----- 일별 막대 -----
  const daily = alertsByDay(periodAlerts, periodInfo.days, now).map((day) => {
    const counts: Record<string, number> = { emergency: 0, no_response: 0, offline: 0, temperature: 0 }
    for (const alert of day.alerts) counts[statsKindOf(alert.kind)] += 1
    return { label: formatMonthDay(day.date), counts }
  })
  const dayLabels = daily.map((day) => day.label)
  const firstDay = dayLabels[0]
  const lastDay = dayLabels[dayLabels.length - 1]

  // ----- 전체 기록 표 (기간 + 검색 + 종류 + 상태) -----
  // 아직 끝나지 않은 알림은 기간보다 오래됐어도 남긴다 (기간을 좁혔다고 열린 알림이 사라지면 안 된다).
  const inPeriod = new Set(alertsInLastDays(allAlerts, periodInfo.days, now).map((alert) => alert.id))
  const tableAlerts = allAlerts.filter((alert) => inPeriod.has(alert.id) || alert.state !== 'closed')
  const hasTestAlerts = tableAlerts.some((alert) => alert.test_mode)
  const keyword = query.trim()
  const rows = sortForHistory(tableAlerts).filter((alert) => {
    if (kindFilter !== 'all' && alert.kind !== kindFilter) return false
    if (stateFilter !== 'all' && alert.state !== stateFilter) return false
    if (keyword === '') return true
    return (aliasOf.get(alert.household_id) ?? UNKNOWN_HOUSEHOLD).includes(keyword)
  })

  return (
    <>
      <PageHeader crumbs={[{ label: '알림 이력' }, { label: `최근 ${periodInfo.label}` }]}>
        <div className="history-header-tools">
          <RefreshNote
            at={alertsQuery.dataUpdatedAt || null}
            failed={alertsQuery.isError && alertsQuery.data !== undefined}
          />
          <SegmentedControl
            label="기간 선택"
            options={PERIODS}
            value={period}
            onChange={setPeriod}
          />
        </div>
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <LoadGate queries={[alertsQuery, statusQuery]}>
          <SummaryRow>
            <SummaryCard
              bold
              label={`${periodInfo.label} 알림`}
              icon="bell"
              value={`${periodAlerts.length}건`}
              note={stateNote}
            />
            <SummaryCard
              bold
              label="확인까지 (중앙값)"
              icon="clock"
              value={medianAck === null ? NO_VALUE : formatMinutes(medianAck)}
              note="보호자 확인 기준 · 목표 30분 안"
            />
            <SummaryCard
              bold
              label="기관 방문"
              icon="user-round"
              value={`${visits}건`}
              note={
                visits === 0
                  ? '방문 요청 없음'
                  : `방문 요청 ${visits}건 · 결과 입력 ${visitResults}건`
              }
            />
            <SummaryCard
              bold
              label="사람 도움이 필요했던 알림"
              icon="shield-check"
              value={closedCount === 0 ? NO_VALUE : `${neededHelp} / ${closedCount}`}
              note={
                closedCount === 0 ? '종료된 알림 없음' : `종료 ${closedCount}건 중 · ${reasonNote}`
              }
            />
          </SummaryRow>

          <div className="history-chart-row">
            <Card className="history-daily-card" gap={10}>
              <CardHeader title="일별 알림" description={`종류별 · ${firstDay} ~ ${lastDay}`}>
                <div className="history-daily-legend">
                  {DAILY_SERIES.map((series) => (
                    <LegendItem key={series.key} color={series.color} label={series.label} />
                  ))}
                </div>
              </CardHeader>
              <DailyStackedBars
                days={daily}
                series={DAILY_SERIES}
                axisLabels={pickAxisLabels(dayLabels)}
                summary={`${firstDay}부터 ${lastDay}까지 일별 알림 ${periodAlerts.length}건 (종류별)`}
              />
            </Card>

            <Card className="history-reason-card" gap={10}>
              <CardHeader title="종료 사유" description={`종료 ${closedCount}건`} />
              <div className="history-reason-body">
                <RingChart
                  slices={
                    closedCount === 0
                      ? [{ name: '종료된 알림 없음', value: 1, fill: 'var(--muted)' }]
                      : reasonSlices
                  }
                  size={110}
                  thickness={REASON_RING_THICKNESS}
                  gapAngle={2.5}
                  summary={`종료 사유: ${reasonSummary}`}
                >
                  <strong className="history-reason-total">{closedCount}건</strong>
                </RingChart>
                <div className="history-reason-legend">
                  {reasonSlices.map((slice) => (
                    <LegendItem
                      key={slice.name}
                      color={slice.fill}
                      label={slice.name}
                      value={slice.value}
                    />
                  ))}
                </div>
              </div>
            </Card>
          </div>

          <Card>
            <CardHeader
              title="전체 기록"
              description={
                hasTestAlerts
                  ? '최신 순 · 진행 중 먼저 · 시험 알림은 위 집계에 넣지 않음'
                  : '최신 순 · 진행 중 먼저'
              }
            >
              <div className="history-table-tools">
                <label className="history-search">
                  <Icon name="search" size={18} />
                  <input
                    type="search"
                    aria-label="가구 별칭 검색"
                    placeholder="가구 별칭 검색"
                    value={query}
                    onChange={(event) => setQuery(event.target.value)}
                  />
                </label>
                <FilterSelect
                  name="종류"
                  options={KIND_OPTIONS}
                  value={kindFilter}
                  onChange={setKindFilter}
                />
                <FilterSelect
                  name="상태"
                  options={STATE_OPTIONS}
                  value={stateFilter}
                  onChange={setStateFilter}
                />
              </div>
            </CardHeader>

            <div className="data-table history-table" role="table" aria-label="전체 기록">
              <div className="data-table-head" role="row">
                <span role="columnheader">발생</span>
                <span role="columnheader">가구</span>
                <span role="columnheader">종류</span>
                <span role="columnheader">상태</span>
                <span role="columnheader">확인까지</span>
                <span role="columnheader">처리한 사람</span>
                <span role="columnheader">종료 사유</span>
                <span role="columnheader">
                  <span className="visually-hidden">가구 상세 보기</span>
                </span>
              </div>
              {rows.map((alert) => {
                const alias = aliasOf.get(alert.household_id)
                // 아직 끝나지 않은 기관 단계 알림(비상 포함)은 줄 전체를 붉게 한다.
                const urgent = alert.stage === 'agency' && alert.state !== 'closed'
                return (
                  <div
                    key={alert.id}
                    className={urgent ? 'data-table-row data-table-row--danger' : 'data-table-row'}
                    role="row"
                  >
                    <span role="cell">
                      {formatDateTime(alertTime(alert))}
                      <span className="history-alert-no">{formatAlertNo(alert.alert_no)}</span>
                    </span>
                    <span role="cell">
                      {alias ? (
                        <Link
                          to={`/households/${alert.household_id}`}
                          className="data-table-row-link history-alias"
                        >
                          {alias}
                        </Link>
                      ) : (
                        <span className="history-unknown">{UNKNOWN_HOUSEHOLD}</span>
                      )}
                    </span>
                    <span role="cell" className="history-badge-cell">
                      <AlertKindBadge kind={alert.kind} />
                      {alert.test_mode ? <NoteTags notes={[TEST_NOTE]} /> : null}
                    </span>
                    <span role="cell" className="history-badge-cell">
                      <AlertStateBadge state={alert.state} label={alertStateLabel(alert)} />
                      {isReconnectedButOpen(alert) ? <NoteTags notes={[RECONNECTED_NOTE]} /> : null}
                    </span>
                    <span role="cell">{responseText(firstResponse(alert))}</span>
                    <span role="cell">{handlerText(alert)}</span>
                    <span role="cell">
                      {alert.close_reason ? CLOSE_REASON_LABEL[alert.close_reason] : NO_VALUE}
                    </span>
                    <span role="cell" className="history-chevron">
                      {alias ? <Icon name="chevron-right" size={14} /> : null}
                    </span>
                  </div>
                )
              })}
              {rows.length === 0 ? (
                <div className="data-table-row history-empty" role="row">
                  <span role="cell">조건에 맞는 기록이 없습니다.</span>
                </div>
              ) : null}
            </div>
          </Card>
        </LoadGate>
      </main>
    </>
  )
}

export default AlertHistoryPage

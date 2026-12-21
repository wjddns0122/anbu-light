import { useState } from 'react'
import { Link } from 'react-router-dom'
import { AlertKindBadge, AlertStateBadge } from '../components/AlertBadges.tsx'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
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
import { formatHourMinute, formatMonthDay } from '../data/format.ts'
import {
  alertsInLastDays,
  closeReasonCounts,
  dailyAlertCounts,
  handledBy,
  medianGuardianAckMinutes,
  minutesToAck,
  sortForHistory,
  visitRequestCount,
} from '../data/mock-alert-history.ts'
import { findHousehold } from '../data/mock.ts'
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
  { key: 'temp', label: '온도', color: 'var(--chart-1)' },
]

/** 종료 사유 고리의 두께(px). 지름 110에 안쪽 반지름 34.4. */
const REASON_RING_THICKNESS = 20.6

const NO_VALUE = '—'

type KindFilter = 'all' | AlertKind
type StateFilter = 'all' | AlertState

const KIND_OPTIONS: { value: KindFilter; label: string }[] = [
  { value: 'all', label: '전체' },
  ...ALERT_KINDS.map((kind) => ({ value: kind, label: ALERT_KIND_LABEL[kind] })),
]

const STATE_OPTIONS: { value: StateFilter; label: string }[] = [
  { value: 'all', label: '전체' },
  ...ALERT_STATES.map((state) => ({ value: state, label: ALERT_STATE_LABEL[state] })),
]

/** "12.30 09:59" */
function formatDateTime(value: string): string {
  return `${formatMonthDay(value)} ${formatHourMinute(value)}`
}

/** "11분", "2시간", "2시간 5분" */
function formatMinutes(minutes: number): string {
  const rounded = Math.round(minutes)
  if (rounded < 60) return `${rounded}분`
  const hours = Math.floor(rounded / 60)
  const rest = rounded % 60
  return rest === 0 ? `${hours}시간` : `${hours}시간 ${rest}분`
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

/** D5 알림 이력 (PRD F6). 기간별 집계와 전체 기록 표. */
function AlertHistoryPage() {
  const [period, setPeriod] = useState<Period>('30d')
  const [query, setQuery] = useState('')
  const [kindFilter, setKindFilter] = useState<KindFilter>('all')
  const [stateFilter, setStateFilter] = useState<StateFilter>('all')
  const periodInfo = PERIODS.find((item) => item.value === period) ?? PERIODS[1]

  // ----- 기간 안의 알림과 집계 -----
  const periodAlerts = alertsInLastDays(periodInfo.days)
  const stateCounts = { open: 0, acknowledged: 0, visit_requested: 0, closed: 0 }
  for (const alert of periodAlerts) stateCounts[alert.state] += 1

  const stateNote = [
    `진행 중 ${stateCounts.open}`,
    `보호자 확인 ${stateCounts.acknowledged}`,
    ...(stateCounts.visit_requested > 0 ? [`방문 요청 ${stateCounts.visit_requested}`] : []),
    `종료 ${stateCounts.closed}`,
  ].join(' · ')

  const medianAck = medianGuardianAckMinutes(periodAlerts)
  const visits = visitRequestCount(periodAlerts)

  const reasonCounts = closeReasonCounts(periodAlerts)
  const closedCount = stateCounts.closed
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
  const reasonSummary = reasonSlices.map((slice) => `${slice.name} ${slice.value}건`).join(', ')

  // ----- 일별 막대 -----
  const daily = dailyAlertCounts(periodInfo.days).map((day) => ({
    label: formatMonthDay(day.date),
    counts: day.counts,
  }))
  const dayLabels = daily.map((day) => day.label)
  const firstDay = dayLabels[0]
  const lastDay = dayLabels[dayLabels.length - 1]

  // ----- 전체 기록 표 (기간 + 검색 + 종류 + 상태) -----
  const keyword = query.trim()
  const rows = sortForHistory(periodAlerts).filter((alert) => {
    if (kindFilter !== 'all' && alert.kind !== kindFilter) return false
    if (stateFilter !== 'all' && alert.state !== stateFilter) return false
    if (keyword === '') return true
    const alias = findHousehold(alert.household_id)?.alias ?? ''
    return alias.includes(keyword)
  })

  return (
    <>
      <PageHeader crumbs={[{ label: '알림 이력' }, { label: `최근 ${periodInfo.label}` }]}>
        <div className="history-header-tools">
          <RefreshNote />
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
            note={visits === 0 ? '방문 요청 없이 모두 보호자가 처리' : `방문 요청 ${visits}건`}
          />
          <SummaryCard
            bold
            label="사람 도움이 필요했던 알림"
            icon="shield-check"
            value={`${neededHelp} / ${closedCount}`}
            note={closedCount === 0 ? '종료된 알림 없음' : `종료 ${closedCount}건 중 · ${reasonNote}`}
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
                slices={reasonSlices}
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
          <CardHeader title="전체 기록" description="최신 순 · 진행 중 먼저">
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
              const household = findHousehold(alert.household_id)
              const ackMinutes = minutesToAck(alert)
              // 아직 끝나지 않은 비상 알림은 줄 전체를 붉게 한다.
              const urgent = alert.kind === 'emergency' && alert.state !== 'closed'
              return (
                <div
                  key={alert.id}
                  className={urgent ? 'data-table-row data-table-row--danger' : 'data-table-row'}
                  role="row"
                >
                  <span role="cell">{formatDateTime(alert.created_at)}</span>
                  <span role="cell">
                    {household ? (
                      <Link
                        to={`/households/${household.id}`}
                        className="data-table-row-link history-alias"
                      >
                        {household.alias}
                      </Link>
                    ) : (
                      NO_VALUE
                    )}
                  </span>
                  <span role="cell" className="history-badge-cell">
                    <AlertKindBadge kind={alert.kind} />
                  </span>
                  <span role="cell" className="history-badge-cell">
                    <AlertStateBadge state={alert.state} />
                  </span>
                  <span role="cell">
                    {ackMinutes === null ? NO_VALUE : formatMinutes(ackMinutes)}
                  </span>
                  <span role="cell">{handledBy(alert) ?? NO_VALUE}</span>
                  <span role="cell">
                    {alert.close_reason ? CLOSE_REASON_LABEL[alert.close_reason] : NO_VALUE}
                  </span>
                  <span role="cell" className="history-chevron">
                    {household ? <Icon name="chevron-right" size={14} /> : null}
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
      </main>
    </>
  )
}

export default AlertHistoryPage

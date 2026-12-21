import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import LoadGate from '../components/LoadGate.tsx'
import NoteTags from '../components/NoteTags.tsx'
import SegmentedControl from '../components/SegmentedControl.tsx'
import StatusBadge from '../components/StatusBadge.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import DonutChart from '../components/charts/DonutChart.tsx'
import HourBars from '../components/charts/HourBars.tsx'
import Sparkline from '../components/charts/Sparkline.tsx'
import TrendAreaChart from '../components/charts/TrendAreaChart.tsx'
import { describeSummary, hourCells, summarizeCells } from '../data/activity.ts'
import {
  alertTime,
  alertsByDay,
  guardianAckWithin,
  medianGuardianAckMinutes,
  realAlerts,
} from '../data/alert-view.ts'
import type { HouseholdStatusRow } from '../data/db.ts'
import {
  NO_VALUE,
  formatHourMinute,
  formatHumidity,
  formatMonthDay,
  formatRecent,
  formatTemp,
  kstDayNumber,
  kstMonthKey,
} from '../data/format.ts'
import {
  householdNotes,
  isDeviceOffline,
  isServerDelayed,
  needsAttention,
  oldestStatusAt,
} from '../data/household-view.ts'
import { useNow } from '../data/now.ts'
import {
  useAlerts,
  useDeviceAssignments,
  useHourlyActivity,
  useHouseholdStatuses,
  useOfflineSpans,
} from '../data/queries.ts'
import { STATUS_CHART_COLOR, STATUS_LABEL } from '../data/status.ts'
import { tempLevel } from '../data/thresholds.ts'
import { HOUSEHOLD_STATUSES, type HouseholdStatus } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/DataTable.css'
import './HouseholdListPage.css'

const PERIODS = [
  { value: '7d', label: '7일', days: 7 },
  { value: '30d', label: '30일', days: 30 },
  { value: '3m', label: '3개월', days: 90 },
] as const

type Period = (typeof PERIODS)[number]['value']

const TREND_SERIES = [
  { dataKey: 'guardian', label: '보호자 단계', color: 'var(--chart-2)' },
  { dataKey: 'agency', label: '기관 단계', color: 'var(--chart-1)' },
]

/** 요약 카드의 작은 추이선이 보여 주는 날 수. */
const SPARK_DAYS = 7

/** 24시간 움직임 막대가 가득 차는 값의 아래 한계 (조용한 날에도 막대가 과장되지 않게). */
const MIN_BAR_MAX = 10

/** 아래 축에 놓을 날짜 5개 (처음, 1/4, 1/2, 3/4, 끝). */
function axisLabels(dates: string[]): string[] {
  const last = dates.length - 1
  return [0, 1, 2, 3, 4].map((step) => formatMonthDay(dates[Math.floor((last * step) / 4)]))
}

/** 지난달과 견준 말. */
function comparedToLastMonth(thisMonth: number, lastMonth: number): string {
  if (thisMonth === lastMonth) return `지난달과 같음 (${lastMonth}건)`
  const diff = Math.abs(thisMonth - lastMonth)
  return thisMonth > lastMonth ? `지난달보다 ${diff}건 많음` : `지난달보다 ${diff}건 적음`
}

/** "마지막 수신" 칸에 쓸 글. */
function lastSeenText(row: HouseholdStatusRow, now: Date): string {
  if (row.device_id === null) return '기기 없음'
  if (row.last_seen_at === null) return '아직 수신 없음'
  return formatRecent(row.last_seen_at, now)
}

/** D2 가구 목록 (PRD F6). 위험한 가구부터 보여 준다. */
function HouseholdListPage() {
  const now = useNow()
  const [period, setPeriod] = useState<Period>('30d')
  const periodInfo = PERIODS.find((item) => item.value === period) ?? PERIODS[1]

  const statusQuery = useHouseholdStatuses()
  const alertsQuery = useAlerts()
  const activityQuery = useHourlyActivity(24)
  const assignmentsQuery = useDeviceAssignments()
  const spansQuery = useOfflineSpans(SPARK_DAYS)

  const households = useMemo(() => statusQuery.data ?? [], [statusQuery.data])
  // 통계에는 시험 알림을 넣지 않는다 (I3 1절 7번).
  const alerts = useMemo(() => realAlerts(alertsQuery.data ?? []), [alertsQuery.data])
  const activity = activityQuery.data
  const assignments = assignmentsQuery.data
  const spans = spansQuery.data ?? []

  // ----- 지금 상태 -----
  const counts = Object.fromEntries(
    HOUSEHOLD_STATUSES.map((status) => [
      status,
      households.filter((household) => household.status === status).length,
    ]),
  ) as Record<HouseholdStatus, number>
  const attention = households.filter(needsAttention)
  // 카드의 수(기관 단계 알림이 열린 가구)와 같은 기준으로 설명을 쓴다. 상태별 수는 옆의 분포 카드에 있다.
  const agencyAlertCount = attention.reduce((sum, row) => sum + row.agency_alert_count, 0)
  const attentionEmergencies = attention.filter((row) => row.status === 'emergency').length
  const attentionNote =
    attention.length === 0
      ? '기관 단계 알림 없음'
      : `기관 단계 알림 ${agencyAlertCount}건${attentionEmergencies > 0 ? ` · 비상 ${attentionEmergencies}곳` : ''}`
  const offline = households.filter((household) => isDeviceOffline(household, now))
  const firstOffline = offline[0]
  const statusAt = oldestStatusAt(households)

  // ----- 이번 달 -----
  const monthKey = kstMonthKey(now)
  const lastMonthKey = kstMonthKey(new Date(new Date(`${monthKey}-01T00:00:00+09:00`).getTime() - 1))
  const thisMonth = alerts.filter((alert) => kstMonthKey(alertTime(alert)) === monthKey)
  const lastMonthCount = alerts.filter(
    (alert) => kstMonthKey(alertTime(alert)) === lastMonthKey,
  ).length
  const medianAck = medianGuardianAckMinutes(thisMonth)
  const ackWithin30 = guardianAckWithin(thisMonth, 30)

  // ----- 작은 추이선 (최근 7일, 날짜별) -----
  const sparkDays = alertsByDay(alerts, SPARK_DAYS, now)
  const dailyAck = sparkDays
    .map((day) => medianGuardianAckMinutes(day.alerts))
    .filter((value): value is number => value !== null)
  const firstSparkDay = kstDayNumber(now) - (SPARK_DAYS - 1)
  const dailyOffline = Array.from(
    { length: SPARK_DAYS },
    (_, index) =>
      spans.filter(
        (span) => !span.test_mode && kstDayNumber(span.started_at) === firstSparkDay + index,
      ).length,
  )

  // ----- 알림 발생 추이 -----
  const trend = alertsByDay(alerts, periodInfo.days, now).map((day) => ({
    date: day.date,
    guardian: day.alerts.filter((alert) => alert.stage === 'guardian').length,
    agency: day.alerts.filter((alert) => alert.stage === 'agency').length,
  }))

  // ----- 상태 분포 -----
  const slices = HOUSEHOLD_STATUSES.map((status) => ({
    name: STATUS_LABEL[status],
    value: counts[status],
    fill: STATUS_CHART_COLOR[status],
  }))
  const distributionSummary = HOUSEHOLD_STATUSES.map(
    (status) => `${STATUS_LABEL[status]} ${counts[status]}곳`,
  ).join(', ')

  // ----- 가구별 24시간 움직임 -----
  const cellsByHousehold = useMemo(() => {
    const map = new Map<string, ReturnType<typeof hourCells>>()
    if (!activity || !assignments) return map
    for (const household of households) {
      map.set(
        household.household_id,
        hourCells(
          activity.filter((row) => row.household_id === household.household_id),
          assignments.filter((item) => item.household_id === household.household_id),
          24,
          now,
        ),
      )
    }
    return map
  }, [activity, assignments, households, now])
  const barMax = Math.max(
    MIN_BAR_MAX,
    ...[...cellsByHousehold.values()].flat().map((cell) => cell.motion ?? 0),
  )

  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록' }, { label: `${households.length}곳` }]}>
        <RefreshNote
          at={statusAt}
          delayed={isServerDelayed(statusAt, now)}
          failed={statusQuery.isError && statusQuery.data !== undefined}
        />
        <SegmentedControl
          label="기간 선택"
          options={PERIODS}
          value={period}
          onChange={setPeriod}
        />
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <LoadGate queries={[statusQuery, alertsQuery]}>
          <SummaryRow>
            <SummaryCard
              label="지금 확인이 필요한 가구"
              icon="triangle-alert"
              value={`${attention.length}곳`}
              note={attentionNote}
            >
              <Sparkline
                values={sparkDays.map(
                  (day) => day.alerts.filter((alert) => alert.stage === 'agency').length,
                )}
                color="var(--red-600)"
              />
            </SummaryCard>
            <SummaryCard
              label="이번 달 알림"
              icon="bell"
              value={`${thisMonth.length}건`}
              note={comparedToLastMonth(thisMonth.length, lastMonthCount)}
            >
              <Sparkline values={sparkDays.map((day) => day.alerts.length)} color="var(--chart-1)" />
            </SummaryCard>
            <SummaryCard
              label="보호자 확인까지 (중앙값)"
              icon="clock"
              value={medianAck === null ? NO_VALUE : `${Math.round(medianAck)}분`}
              note={
                thisMonth.length === 0
                  ? '이번 달 알림이 없어요'
                  : `${thisMonth.length}건 중 ${ackWithin30}건을 30분 안에 확인`
              }
            >
              {dailyAck.length >= 2 ? <Sparkline values={dailyAck} color="var(--chart-2)" /> : null}
            </SummaryCard>
            <SummaryCard
              label="연결 끊김 기기"
              icon="wifi-off"
              value={`${offline.length}대`}
              note={
                firstOffline
                  ? firstOffline.last_seen_at
                    ? `${firstOffline.alias} · ${formatHourMinute(firstOffline.last_seen_at)}부터`
                    : `${firstOffline.alias} · 아직 수신 없음`
                  : '모든 기기가 연결되어 있습니다'
              }
            >
              <Sparkline values={dailyOffline} color="var(--chart-3)" />
            </SummaryCard>
          </SummaryRow>

          <div className="chart-row">
            <Card className="trend-card" gap={10}>
              <CardHeader
                title="알림 발생 추이"
                description={`최근 ${periodInfo.label} · 단계별 · 시험 알림 제외`}
              >
                <div className="trend-legend">
                  {TREND_SERIES.map((series) => (
                    <LegendItem key={series.dataKey} color={series.color} label={series.label} />
                  ))}
                </div>
              </CardHeader>
              <TrendAreaChart
                data={trend}
                series={TREND_SERIES}
                axisLabels={axisLabels(trend.map((point) => point.date))}
                summary={`최근 ${periodInfo.label} 알림 발생 추이 (보호자 단계, 기관 단계)`}
              />
            </Card>

            <Card className="distribution-card">
              <CardHeader title="지금 상태 분포" description={`가구 ${households.length}곳`} />
              <div className="distribution-body">
                <DonutChart slices={slices} summary={`지금 상태 분포: ${distributionSummary}`}>
                  <strong className="distribution-total">{households.length}곳</strong>
                  <span className="distribution-unit">가구</span>
                </DonutChart>
                <div className="distribution-legend">
                  {HOUSEHOLD_STATUSES.map((status) => (
                    <LegendItem
                      key={status}
                      color={STATUS_CHART_COLOR[status]}
                      label={STATUS_LABEL[status]}
                      value={counts[status]}
                    />
                  ))}
                </div>
              </div>
            </Card>
          </div>

          <Card>
            <CardHeader
              title="가구별 지금 상태"
              description="위험한 가구부터 · 24시간 움직임은 시간별 감지 횟수 (회색 점은 기록이 없는 시간)"
            />
            {households.length === 0 ? (
              <p className="household-empty">
                담당하는 가구가 아직 없어요. 운영자가 가구를 배정하면 여기에 보여요.
              </p>
            ) : (
              <div
                className="data-table household-table"
                role="table"
                aria-label="가구별 지금 상태"
              >
                <div className="data-table-head" role="row">
                  <span role="columnheader">상태</span>
                  <span role="columnheader">가구</span>
                  <span role="columnheader">마지막 움직임</span>
                  <span role="columnheader">24시간 움직임</span>
                  <span role="columnheader">온도</span>
                  <span role="columnheader">습도</span>
                  <span role="columnheader">마지막 수신</span>
                  <span role="columnheader">
                    <span className="visually-hidden">상세 보기</span>
                  </span>
                </div>
                {households.map((household) => {
                  const cells = cellsByHousehold.get(household.household_id)
                  return (
                    <div
                      key={household.household_id}
                      className={
                        needsAttention(household)
                          ? 'data-table-row data-table-row--danger'
                          : 'data-table-row'
                      }
                      role="row"
                    >
                      <span role="cell">
                        <StatusBadge status={household.status} />
                      </span>
                      <span role="cell" className="household-name">
                        <Link
                          to={`/households/${household.household_id}`}
                          className="data-table-row-link household-alias"
                        >
                          {household.alias}
                        </Link>
                        {household.device_id ? (
                          <span className="household-device">{household.device_id}</span>
                        ) : null}
                        <NoteTags notes={householdNotes(household, now)} />
                      </span>
                      <span role="cell">{formatRecent(household.last_motion_at, now)}</span>
                      <span role="cell">
                        {cells ? (
                          <HourBars
                            values={cells.map((cell) => cell.motion)}
                            max={barMax}
                            width={240}
                            summary={describeSummary(summarizeCells(cells), 24)}
                          />
                        ) : null}
                      </span>
                      <span role="cell" className={`temp temp--${tempLevel(household.temp_c)}`}>
                        {formatTemp(household.temp_c)}
                        {household.env_simulated ? (
                          <span className="env-simulated"> 시험</span>
                        ) : null}
                      </span>
                      <span role="cell">{formatHumidity(household.humidity)}</span>
                      <span
                        role="cell"
                        className={isDeviceOffline(household, now) ? 'last-seen--stale' : undefined}
                      >
                        {lastSeenText(household, now)}
                      </span>
                      <span role="cell" className="row-chevron">
                        <Icon name="chevron-right" size={16} />
                      </span>
                    </div>
                  )
                })}
              </div>
            )}
          </Card>
        </LoadGate>
      </main>
    </>
  )
}

export default HouseholdListPage

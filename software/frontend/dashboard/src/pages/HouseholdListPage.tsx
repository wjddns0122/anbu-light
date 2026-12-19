import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyAlertDialog from '../components/EmergencyAlertDialog.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import SegmentedControl from '../components/SegmentedControl.tsx'
import StatusBadge from '../components/StatusBadge.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import DonutChart from '../components/charts/DonutChart.tsx'
import HourBars from '../components/charts/HourBars.tsx'
import Sparkline from '../components/charts/Sparkline.tsx'
import TrendAreaChart from '../components/charts/TrendAreaChart.tsx'
import { hasResponded, markResponded } from '../data/emergency-ack.ts'
import {
  formatHourMinute,
  formatHumidity,
  formatMonthDay,
  formatTemp,
  formatTime,
} from '../data/format.ts'
import {
  HOURLY_MOTION_MAX,
  alertTrend,
  alerts,
  countByStatus,
  findHousehold,
  hourlyMotion,
  households,
  monthlySummary,
  now,
  summarySparklines,
} from '../data/mock.ts'
import { STATUS_CHART_COLOR, STATUS_LABEL } from '../data/status.ts'
import { tempLevel } from '../data/thresholds.ts'
import { HOUSEHOLD_STATUSES } from '../data/types.ts'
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

/** 아래 축에 놓을 날짜 5개 (처음, 1/4, 1/2, 3/4, 끝). */
function axisLabels(dates: string[]): string[] {
  const last = dates.length - 1
  return [0, 1, 2, 3, 4].map((step) => formatMonthDay(dates[Math.floor((last * step) / 4)]))
}

/** D2 가구 목록 (PRD F6). 위험한 가구부터 보여 준다. */
function HouseholdListPage() {
  const [period, setPeriod] = useState<Period>('30d')
  const periodInfo = PERIODS.find((item) => item.value === period) ?? PERIODS[1]

  // 아직 아무도 처리하지 않은 비상 알림이 있으면 화면 위에 비상 창(D8)을 띄운다.
  const emergencyAlert = alerts.find((alert) => alert.kind === 'emergency' && alert.state === 'open')
  const emergencyHousehold = emergencyAlert ? findHousehold(emergencyAlert.household_id) : undefined
  const [emergencyOpen, setEmergencyOpen] = useState(
    () => emergencyAlert !== undefined && !hasResponded(emergencyAlert.id),
  )

  const counts = countByStatus()
  const needAttention = counts.emergency + counts.alert + counts.offline
  const offlineHouseholds = households.filter((household) => household.status === 'offline')
  const firstOffline = offlineHouseholds[0]

  const trend = alertTrend(periodInfo.days)
  const slices = HOUSEHOLD_STATUSES.map((status) => ({
    name: STATUS_LABEL[status],
    value: counts[status],
    fill: STATUS_CHART_COLOR[status],
  }))
  const distributionSummary = HOUSEHOLD_STATUSES.map(
    (status) => `${STATUS_LABEL[status]} ${counts[status]}곳`,
  ).join(', ')

  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록' }, { label: `${households.length}곳` }]}>
        <RefreshNote />
        <SegmentedControl
          label="기간 선택"
          options={PERIODS}
          value={period}
          onChange={setPeriod}
        />
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <SummaryRow>
          <SummaryCard
            label="지금 확인이 필요한 가구"
            icon="triangle-alert"
            value={`${needAttention}곳`}
            note={`비상 ${counts.emergency} · 알림 ${counts.alert} · 연결 끊김 ${counts.offline}`}
          >
            <Sparkline values={summarySparklines.attention} color="var(--red-600)" />
          </SummaryCard>
          <SummaryCard
            label="이번 달 알림"
            icon="bell"
            value={`${monthlySummary.alertCount}건`}
            note={`지난달보다 ${monthlySummary.alertDiffFromLastMonth}건 많음 (예시)`}
          >
            <Sparkline values={summarySparklines.monthlyAlerts} color="var(--chart-1)" />
          </SummaryCard>
          <SummaryCard
            label="보호자 확인까지 (중앙값)"
            icon="clock"
            value={`${monthlySummary.medianAckMinutes}분`}
            note={`30분 안에 ${monthlySummary.ackWithin30MinPercent}% 확인 (예시)`}
          >
            <Sparkline values={summarySparklines.ackMinutes} color="var(--chart-2)" />
          </SummaryCard>
          <SummaryCard
            label="연결 끊김 기기"
            icon="wifi-off"
            value={`${offlineHouseholds.length}대`}
            note={
              firstOffline
                ? `${firstOffline.alias} · ${formatHourMinute(firstOffline.last_seen_at)}부터`
                : '모든 기기가 연결되어 있습니다'
            }
          >
            <Sparkline values={summarySparklines.offlineDevices} color="var(--chart-3)" />
          </SummaryCard>
        </SummaryRow>

        <div className="chart-row">
          <Card className="trend-card" gap={10}>
            <CardHeader
              title="알림 발생 추이"
              description={`최근 ${periodInfo.label} · 단계별 · 예시`}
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
            description="위험한 가구부터 · 24시간 움직임은 11시부터 지금까지 시간별 감지 횟수(예시)"
          />
          <div className="data-table household-table" role="table" aria-label="가구별 지금 상태">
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
              const motion = hourlyMotion[household.id] ?? []
              const motionTotal = motion.reduce((sum, value) => sum + value, 0)
              return (
                <div
                  key={household.id}
                  className={
                    household.status === 'emergency'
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
                      to={`/households/${household.id}`}
                      className="data-table-row-link household-alias"
                    >
                      {household.alias}
                    </Link>
                    <span className="household-device">{household.device_id}</span>
                  </span>
                  <span role="cell">{formatTime(household.last_motion_at)}</span>
                  <span role="cell">
                    <HourBars
                      values={motion}
                      max={HOURLY_MOTION_MAX}
                      summary={`최근 24시간 움직임 감지 ${motionTotal}회`}
                    />
                  </span>
                  <span role="cell" className={`temp temp--${tempLevel(household.env.temp_c)}`}>
                    {formatTemp(household.env.temp_c)}
                  </span>
                  <span role="cell">{formatHumidity(household.env.humidity)}</span>
                  <span
                    role="cell"
                    className={household.status === 'offline' ? 'last-seen--stale' : undefined}
                  >
                    {formatTime(household.last_seen_at)}
                  </span>
                  <span role="cell" className="row-chevron">
                    <Icon name="chevron-right" size={16} />
                  </span>
                </div>
              )
            })}
          </div>
        </Card>
      </main>

      {emergencyOpen && emergencyAlert && emergencyHousehold ? (
        <EmergencyAlertDialog
          alert={emergencyAlert}
          household={emergencyHousehold}
          now={now}
          onRespond={() => {
            markResponded(emergencyAlert.id)
            setEmergencyOpen(false)
          }}
        />
      ) : null}
    </>
  )
}

export default HouseholdListPage

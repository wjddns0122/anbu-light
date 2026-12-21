import { useMemo, useState } from 'react'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import LoadGate from '../components/LoadGate.tsx'
import SegmentedControl from '../components/SegmentedControl.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import BarList from '../components/charts/BarList.tsx'
import ColumnChart from '../components/charts/ColumnChart.tsx'
import LineAreaChart from '../components/charts/LineAreaChart.tsx'
import RingChart from '../components/charts/RingChart.tsx'
import Sparkline from '../components/charts/Sparkline.tsx'
import SplitBar from '../components/charts/SplitBar.tsx'
import { CLOSE_REASONS, CLOSE_REASON_LABEL } from '../data/alert-labels.ts'
import { realAlerts } from '../data/alert-view.ts'
import { NO_VALUE, kstMonthKey } from '../data/format.ts'
import { useNow } from '../data/now.ts'
import { useAlerts } from '../data/queries.ts'
import {
  PILOT,
  STATS_ALERT_KINDS,
  computeStats,
  type StatsAlertKind,
  type StatsPeriod,
  type StatsSnapshot,
} from '../data/stats-view.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import './StatsPage.css'

/** 문장 안에서 기간을 부르는 말. */
const PERIOD_SCOPE: Record<StatsPeriod, string> = {
  month: '이번 달',
  pilot: '시범 운영 전체',
}

const KIND_LABEL: Record<StatsAlertKind, string> = {
  no_response: '버튼 응답 없음',
  offline: '연결 끊김',
  temperature: '온도',
  emergency: '비상 버튼',
}

const KIND_COLOR: Record<StatsAlertKind, string> = {
  no_response: 'var(--chart-2)',
  offline: 'var(--chart-3)',
  temperature: 'var(--chart-4)',
  emergency: 'var(--chart-1)',
}

const WEEKDAYS = ['월', '화', '수', '목', '금', '토', '일']

const GUARDIAN_COLOR = 'var(--chart-2)'
const AGENCY_COLOR = 'var(--chart-1)'

/** 기록이 없을 때 고리 자리에 그리는 빈 고리. */
const EMPTY_RING = [{ name: '기록 없음', value: 1, fill: 'var(--muted)' }]

const NO_RECORD = '기록 없음'

function percent(part: number, total: number): number {
  return total > 0 ? Math.round((part / total) * 100) : 0
}

/**
 * 작은 추이선은 흐름만 보이면 되므로, 디자인처럼 가장 작은 값이 바닥 가까이,
 * 가장 큰 값이 꼭대기에 오게 옮긴다 (Sparkline은 0부터 그린다).
 */
function toSparkline(values: number[]): number[] {
  const min = Math.min(...values)
  const range = Math.max(...values) - min
  const floor = range > 0 ? range * 0.13 : 1
  return values.map((value) => value - min + floor)
}

/** 요약 카드 아래의 작은 추이선. 점이 2개보다 적으면 흐름이 없으므로 그리지 않는다. */
function Trend({ values, color }: { values: number[]; color: string }) {
  if (values.length < 2) return null
  return <Sparkline values={toSparkline(values)} color={color} />
}

/** 화면 위 안내 한 줄: 값이 어디서 왔는지, 또는 왜 비어 있는지. */
function infoText(stats: StatsSnapshot, period: StatsPeriod): string {
  if (!stats.started) {
    return `시범 운영(${PILOT.label})이 아직 시작되지 않았습니다. 시작하면 이 기간의 기록이 쌓입니다.`
  }
  if (stats.total === 0) return `${PERIOD_SCOPE[period]}에는 아직 알림 기록이 없습니다.`
  return '알림과 처리 기록으로 계산한 값입니다. 시험 알림은 넣지 않습니다.'
}

/** "끝난 단계" 카드 아래 설명: 기관 단계 알림이 언제 일어났는지. */
function agencyNote(stats: StatsSnapshot): string {
  if (!stats.started) return NO_RECORD
  if (stats.agencyStage === 0) return '이 기간에 기관 단계로 넘어간 알림이 없습니다.'
  return `이 기간 기관 단계 알림 ${stats.agencyStage}건 중 ${stats.agencyNight}건이 야간(0~6시)에 발생`
}

/**
 * D6 통계 (PRD F11). 알림과 처리 기록으로 화면에서 계산한다 (I3 10절 9번).
 * 시험 알림은 넣지 않는다. 기록이 없는 값은 0이 아니라 "–"·"기록 없음"으로 보인다.
 */
function StatsPage() {
  const now = useNow()
  const [period, setPeriod] = useState<StatsPeriod>('month')
  const alertsQuery = useAlerts()
  const alerts = useMemo(() => realAlerts(alertsQuery.data ?? []), [alertsQuery.data])
  const stats = computeStats(alerts, period, now)
  const scope = PERIOD_SCOPE[period]

  // 기간 버튼. 앞 칸은 이번 달 이름으로 쓴다 (예: 12월).
  const periods: readonly { value: StatsPeriod; label: string }[] = [
    { value: 'month', label: `${Number(kstMonthKey(now).slice(5))}월` },
    { value: 'pilot', label: '시범 운영 전체' },
  ]

  const { total, kinds, closed, ackWithin30, agencyStage } = stats
  const falseAlarm = stats.closeReasons.false_alarm
  const hasAlerts = total > 0
  const ackPercent = percent(ackWithin30, total)

  const kindSummary = hasAlerts
    ? STATS_ALERT_KINDS.map((kind) => `${KIND_LABEL[kind]} ${kinds[kind]}건`).join(', ')
    : NO_RECORD
  const weekdayItems = WEEKDAYS.map((label, index) => ({
    label,
    value: stats.weekday[index] ?? 0,
  }))
  const weeklyPoints = stats.weeklyAck.map((week) => ({
    label: week.label,
    value: week.value === null ? null : Math.round(week.value),
  }))
  const hasWeeklyAck = weeklyPoints.some((point) => point.value !== null)

  return (
    <>
      <PageHeader crumbs={[{ label: '통계' }]}>
        <RefreshNote
          at={alertsQuery.dataUpdatedAt || null}
          failed={alertsQuery.isError && alertsQuery.data !== undefined}
        />
        <SegmentedControl label="기간 선택" options={periods} value={period} onChange={setPeriod} />
      </PageHeader>

      <main className="page-content">
        <div className="stats-notices">
          <EmergencyNotice />
          {/* 읽어 오기 전에는 "기록이 없다"고 말하지 않는다. */}
          {alertsQuery.data === undefined ? null : (
            <p
              className={
                hasAlerts ? 'stats-info-notice' : 'stats-info-notice stats-info-notice--empty'
              }
              role="note"
            >
              <Icon name="info" size={16} />
              <span>{infoText(stats, period)}</span>
            </p>
          )}
        </div>

        <LoadGate queries={[alertsQuery]}>
          <SummaryRow>
            <SummaryCard
              label={`${scope} 알림`}
              icon="bell"
              value={stats.started ? `${total}건` : NO_VALUE}
              note={
                stats.started
                  ? `비상 ${kinds.emergency} · 응답 없음 ${kinds.no_response} · 온도 ${kinds.temperature} · 연결 끊김 ${kinds.offline}`
                  : NO_RECORD
              }
            >
              <Trend values={stats.sparklines.alerts} color="var(--chart-1)" />
            </SummaryCard>
            <SummaryCard
              label="확인까지 걸린 시간 (중앙값)"
              icon="clock"
              value={
                stats.medianAckMinutes === null
                  ? NO_VALUE
                  : `${Math.round(stats.medianAckMinutes)}분`
              }
              note="알림 발생 → 보호자 확인"
            >
              <Trend values={stats.sparklines.ackMinutes} color="var(--chart-2)" />
            </SummaryCard>
            <SummaryCard
              label="오작동으로 끝난 비율"
              icon="circle-check"
              value={closed === 0 ? NO_VALUE : `${percent(falseAlarm, closed)}%`}
              note={closed === 0 ? '종료된 알림 없음' : `오작동 ${falseAlarm} / 종료 ${closed}`}
            >
              <Trend values={stats.sparklines.falseAlarmPercent} color="var(--chart-4)" />
            </SummaryCard>
            <SummaryCard
              label="기관 단계로 넘어감"
              icon="users"
              value={stats.started ? `${agencyStage}건` : NO_VALUE}
              note={
                !stats.started
                  ? NO_RECORD
                  : agencyStage === 0
                    ? '기관 단계 알림 없음'
                    : `비상 버튼 ${stats.agencyEmergency}건 포함`
              }
            >
              <Trend values={stats.sparklines.agencyStage} color="var(--chart-3)" />
            </SummaryCard>
          </SummaryRow>

          <div className="stats-row">
            <Card className="stats-row-card">
              <CardHeader
                title="알림 종류"
                description={hasAlerts ? `${scope} ${total}건` : `${scope} · ${NO_RECORD}`}
              />
              <div className="stats-kind-body">
                <RingChart
                  slices={
                    hasAlerts
                      ? STATS_ALERT_KINDS.map((kind) => ({
                          name: KIND_LABEL[kind],
                          value: kinds[kind],
                          fill: KIND_COLOR[kind],
                        }))
                      : EMPTY_RING
                  }
                  size={140}
                  thickness={26.6}
                  gapAngle={2.3}
                  summary={`알림 종류: ${kindSummary}`}
                >
                  <strong className="stats-ring-total">
                    {stats.started ? `${total}건` : NO_VALUE}
                  </strong>
                  <span className="stats-ring-unit">알림</span>
                </RingChart>
                <div className="stats-kind-legend">
                  {STATS_ALERT_KINDS.map((kind) => (
                    <LegendItem
                      key={kind}
                      color={KIND_COLOR[kind]}
                      label={KIND_LABEL[kind]}
                      value={stats.started ? kinds[kind] : NO_VALUE}
                    />
                  ))}
                </div>
              </div>
            </Card>

            <Card className="stats-row-card" gap={10}>
              <CardHeader
                title="요일별 알림"
                description={hasAlerts ? scope : `${scope} · ${NO_RECORD}`}
              />
              <ColumnChart
                items={weekdayItems}
                color="var(--chart-1)"
                summary={
                  hasAlerts
                    ? `요일별 알림: ${weekdayItems.map((item) => `${item.label} ${item.value}건`).join(', ')}`
                    : `요일별 알림: ${NO_RECORD}`
                }
              />
            </Card>

            <Card className="stats-row-card" gap={10}>
              <CardHeader
                title="확인까지 걸린 시간"
                description="주별 중앙값(분) · 보호자 확인 기준"
              />
              {hasWeeklyAck ? (
                <LineAreaChart
                  points={weeklyPoints}
                  color="var(--chart-2)"
                  summary={`주별 확인 시간 중앙값: ${weeklyPoints
                    .map((point) =>
                      point.value === null
                        ? `${point.label} ${NO_RECORD}`
                        : `${point.label} ${point.value}분`,
                    )
                    .join(', ')}`}
                />
              ) : (
                <p className="stats-empty">보호자가 확인한 알림이 아직 없습니다.</p>
              )}
            </Card>
          </div>

          <div className="stats-row">
            <Card className="stats-row-card" gap={10}>
              <CardHeader
                title="종료 사유"
                description={
                  closed === 0
                    ? '알림을 끝낼 때 고른 사유 · 종료된 알림 없음'
                    : `알림을 끝낼 때 고른 사유 · 종료 ${closed}건`
                }
              />
              <BarList
                label="종료 사유별 건수"
                items={CLOSE_REASONS.map((reason) => ({
                  label: CLOSE_REASON_LABEL[reason],
                  value: stats.closeReasons[reason],
                  // 오작동은 줄여야 하는 값이라 다른 색으로 구분한다.
                  color: reason === 'false_alarm' ? 'var(--chart-1)' : undefined,
                }))}
              />
            </Card>

            <Card className="stats-side-card">
              <CardHeader
                title="30분 안에 확인한 비율"
                description={hasAlerts ? `${total}건 중 ${ackWithin30}건` : NO_RECORD}
              />
              <div className="stats-gauge">
                <RingChart
                  slices={
                    hasAlerts
                      ? [
                          { name: '30분 안', value: ackWithin30, fill: GUARDIAN_COLOR },
                          { name: '30분 넘음', value: total - ackWithin30, fill: 'var(--muted)' },
                        ]
                      : EMPTY_RING
                  }
                  size={132}
                  thickness={13.2}
                  summary={
                    hasAlerts
                      ? `보호자가 30분 안에 확인한 비율 ${ackPercent}% (${total}건 중 ${ackWithin30}건)`
                      : `30분 안에 확인한 비율: ${NO_RECORD}`
                  }
                >
                  <strong className="stats-ring-percent">
                    {hasAlerts ? `${ackPercent}%` : NO_VALUE}
                  </strong>
                </RingChart>
              </div>
            </Card>

            <Card className="stats-side-card">
              <CardHeader
                title="끝난 단계"
                description={
                  closed === 0 ? '종료된 알림 없음' : `종료 ${closed}건 · 보호자 단계 vs 기관 단계`
                }
              />
              <SplitBar
                segments={[
                  { name: '보호자 단계', value: stats.endedAtGuardian, color: GUARDIAN_COLOR },
                  { name: '기관 단계', value: stats.endedAtAgency, color: AGENCY_COLOR },
                ]}
                summary={
                  closed === 0
                    ? '끝난 단계: 종료된 알림 없음'
                    : `끝난 단계: 보호자 단계에서 끝남 ${stats.endedAtGuardian}건, 기관 단계까지 감 ${stats.endedAtAgency}건`
                }
              />
              <LegendItem
                color={GUARDIAN_COLOR}
                label="보호자 단계에서 끝남"
                value={stats.endedAtGuardian}
              />
              <LegendItem
                color={AGENCY_COLOR}
                label="기관 단계까지 감"
                value={stats.endedAtAgency}
              />
              <p className="stats-note">{agencyNote(stats)}</p>
            </Card>
          </div>
        </LoadGate>
      </main>
    </>
  )
}

export default StatsPage

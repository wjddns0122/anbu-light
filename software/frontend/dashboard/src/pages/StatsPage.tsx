import { useState } from 'react'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import SegmentedControl from '../components/SegmentedControl.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import BarList from '../components/charts/BarList.tsx'
import ColumnChart from '../components/charts/ColumnChart.tsx'
import LineAreaChart from '../components/charts/LineAreaChart.tsx'
import RingChart from '../components/charts/RingChart.tsx'
import Sparkline from '../components/charts/Sparkline.tsx'
import SplitBar from '../components/charts/SplitBar.tsx'
import { CLOSE_REASONS, CLOSE_REASON_LABEL } from '../data/alert-labels.ts'
import { formatMonthDay } from '../data/format.ts'
import {
  STATS_ALERT_KINDS,
  statsByPeriod,
  type StatsAlertKind,
  type StatsPeriod,
} from '../data/mock-stats.ts'
import { now } from '../data/mock.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import './StatsPage.css'

/** 기간 버튼. 앞 칸은 이번 달 이름으로 쓴다 (예: 12월). */
const PERIODS: readonly { value: StatsPeriod; label: string }[] = [
  { value: 'month', label: `${Number(formatMonthDay(now).split('.')[0])}월` },
  { value: 'pilot', label: '시범 운영 전체' },
]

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

/** D6 통계 (PRD F11). 지금은 모두 예시 값이다. */
function StatsPage() {
  const [period, setPeriod] = useState<StatsPeriod>('month')
  const stats = statsByPeriod[period]
  const scope = PERIOD_SCOPE[period]

  const kinds = stats.alertsByKind
  const total = STATS_ALERT_KINDS.reduce((sum, kind) => sum + kinds[kind], 0)
  const ackWithin30 = stats.ackWithin30Count
  const agencyStage = total - ackWithin30
  const falseAlarm = stats.closeReasons.false_alarm
  const ackPercent = percent(ackWithin30, total)

  const kindSummary = STATS_ALERT_KINDS.map((kind) => `${KIND_LABEL[kind]} ${kinds[kind]}건`).join(', ')
  const weekdayItems = WEEKDAYS.map((label, index) => ({
    label,
    value: stats.alertsByWeekday[index] ?? 0,
  }))
  const weeklyPoints = stats.weeklyAckMinutes.map((value, index) => ({
    label: `${index + 1}주`,
    value,
  }))

  return (
    <>
      <PageHeader crumbs={[{ label: '통계' }]}>
        <RefreshNote />
        <SegmentedControl label="기간 선택" options={PERIODS} value={period} onChange={setPeriod} />
      </PageHeader>

      <main className="page-content">
        <div className="stats-notices">
          <EmergencyNotice />
          <p className="stats-example-notice" role="note">
            <Icon name="info" size={16} />
            <span>
              지금 숫자는 모두 예시입니다. 시범 운영(12.30~1.11) 기록이 쌓이면 실제 값으로
              바뀝니다.
            </span>
          </p>
        </div>

        <SummaryRow>
          <SummaryCard
            label={`${scope} 알림`}
            icon="bell"
            value={`${total}건`}
            note={`비상 ${kinds.emergency} · 응답 없음 ${kinds.no_response} · 온도 ${kinds.temperature} · 연결 끊김 ${kinds.offline}`}
          >
            <Sparkline values={toSparkline(stats.sparklines.alerts)} color="var(--chart-1)" />
          </SummaryCard>
          <SummaryCard
            label="확인까지 걸린 시간 (중앙값)"
            icon="clock"
            value={`${stats.medianAckMinutes}분`}
            note="알림 발생 → 보호자 확인"
          >
            <Sparkline values={toSparkline(stats.sparklines.ackMinutes)} color="var(--chart-2)" />
          </SummaryCard>
          <SummaryCard
            label="오작동으로 끝난 비율"
            icon="circle-check"
            value={`${percent(falseAlarm, total)}%`}
            note={`오작동 ${falseAlarm} / 전체 ${total}`}
          >
            <Sparkline values={toSparkline(stats.sparklines.falseAlarmPercent)} color="var(--chart-4)" />
          </SummaryCard>
          <SummaryCard
            label="기관 단계로 넘어감"
            icon="users"
            value={`${agencyStage}건`}
            note="보호자가 30분 안에 확인 못 함"
          >
            <Sparkline values={toSparkline(stats.sparklines.agencyStage)} color="var(--chart-3)" />
          </SummaryCard>
        </SummaryRow>

        <div className="stats-row">
          <Card className="stats-row-card">
            <CardHeader title="알림 종류" description={`${scope} ${total}건`} />
            <div className="stats-kind-body">
              <RingChart
                slices={STATS_ALERT_KINDS.map((kind) => ({
                  name: KIND_LABEL[kind],
                  value: kinds[kind],
                  fill: KIND_COLOR[kind],
                }))}
                size={140}
                thickness={26.6}
                gapAngle={2.3}
                summary={`알림 종류: ${kindSummary}`}
              >
                <strong className="stats-ring-total">{total}건</strong>
                <span className="stats-ring-unit">알림</span>
              </RingChart>
              <div className="stats-kind-legend">
                {STATS_ALERT_KINDS.map((kind) => (
                  <LegendItem
                    key={kind}
                    color={KIND_COLOR[kind]}
                    label={KIND_LABEL[kind]}
                    value={kinds[kind]}
                  />
                ))}
              </div>
            </div>
          </Card>

          <Card className="stats-row-card" gap={10}>
            <CardHeader title="요일별 알림" description={`${scope} · 예시`} />
            <ColumnChart
              items={weekdayItems}
              color="var(--chart-1)"
              summary={`요일별 알림: ${weekdayItems.map((item) => `${item.label} ${item.value}건`).join(', ')}`}
            />
          </Card>

          <Card className="stats-row-card" gap={10}>
            <CardHeader title="확인까지 걸린 시간" description="주별 중앙값(분) · 예시" />
            <LineAreaChart
              points={weeklyPoints}
              color="var(--chart-2)"
              summary={`주별 확인 시간 중앙값: ${weeklyPoints.map((point) => `${point.label} ${point.value}분`).join(', ')}`}
            />
          </Card>
        </div>

        <div className="stats-row">
          <Card className="stats-row-card" gap={10}>
            <CardHeader title="종료 사유" description="알림을 끝낼 때 고른 사유" />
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
              description={`${total}건 중 ${ackWithin30}건`}
            />
            <div className="stats-gauge">
              <RingChart
                slices={
                  total > 0
                    ? [
                        { name: '30분 안', value: ackWithin30, fill: GUARDIAN_COLOR },
                        { name: '30분 넘음', value: total - ackWithin30, fill: 'var(--muted)' },
                      ]
                    : [{ name: '기록 없음', value: 1, fill: 'var(--muted)' }]
                }
                size={132}
                thickness={13.2}
                summary={`30분 안에 확인한 비율 ${ackPercent}% (${total}건 중 ${ackWithin30}건)`}
              >
                <strong className="stats-ring-percent">{ackPercent}%</strong>
              </RingChart>
            </div>
          </Card>

          <Card className="stats-side-card">
            <CardHeader title="끝난 단계" description="보호자 단계 vs 기관 단계" />
            <SplitBar
              segments={[
                { name: '보호자 단계', value: ackWithin30, color: GUARDIAN_COLOR },
                { name: '기관 단계', value: agencyStage, color: AGENCY_COLOR },
              ]}
              summary={`끝난 단계: 보호자 단계에서 끝남 ${ackWithin30}건, 기관 단계까지 감 ${agencyStage}건`}
            />
            <LegendItem color={GUARDIAN_COLOR} label="보호자 단계에서 끝남" value={ackWithin30} />
            <LegendItem color={AGENCY_COLOR} label="기관 단계까지 감" value={agencyStage} />
            <p className="stats-note">{stats.agencyStageNote}</p>
          </Card>
        </div>
      </main>
    </>
  )
}

export default StatsPage

import { useId, useState, type CSSProperties, type ReactNode } from 'react'
import { Link, useParams } from 'react-router-dom'
import {
  Area,
  ComposedChart,
  Line,
  Pie,
  PieChart,
  ResponsiveContainer,
  YAxis,
} from 'recharts'
import { AlertKindBadge, AlertStateBadge } from '../components/AlertBadges.tsx'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import LifeSettingsCard, { type LifeSettingsState } from '../components/LifeSettingsCard.tsx'
import LifeSettingsDialog from '../components/LifeSettingsDialog.tsx'
import LoadGate from '../components/LoadGate.tsx'
import NoteTags from '../components/NoteTags.tsx'
import StatusBadge from '../components/StatusBadge.tsx'
import VisitResultDialog from '../components/VisitResultDialog.tsx'
import { hourCells, missingNotes, summarizeCells, type HourCell } from '../data/activity.ts'
import {
  ALERT_KIND_LABEL,
  ALERT_STAGE_LABEL,
  CLOSE_REASONS,
  CLOSE_REASON_LABEL,
} from '../data/alert-labels.ts'
import {
  actionLabel,
  actorName,
  actorOf,
  alertStateLabel,
  alertTime,
  firstResponse,
  isReconnectedButOpen,
} from '../data/alert-view.ts'
import { useStaff } from '../data/auth-context.ts'
import type {
  AlertActionRow,
  AlertWithActions,
  DeviceAssignmentRow,
  Guardian,
  HourlyActivityRow,
  HouseholdStatusRow,
  VisitResultRow,
} from '../data/db.ts'
import { describeError } from '../data/errors.ts'
import {
  formatAlertNo,
  formatDateTime,
  formatHumidity,
  formatPhone,
  formatRecent,
  formatTemp,
  kstHour,
} from '../data/format.ts'
import {
  MET_WITH_LABEL,
  awaitingVisitResult,
  formatDuration,
  formatWhen,
  minutesFrom,
  withSubjectParticle,
} from '../data/household-detail-view.ts'
import {
  householdNotes,
  isDeviceOffline,
  isServerDelayed,
  type Note,
} from '../data/household-view.ts'
import { DEFAULT_IDLE_LIMIT_MIN } from '../data/life-settings.ts'
import { useNow } from '../data/now.ts'
import {
  useAlertMutations,
  useAlerts,
  useDeviceAssignments,
  useDeviceStatuses,
  useGuardians,
  useHourlyActivity,
  useHouseholdSettings,
  useHouseholdStatuses,
  useUpdateHouseholdSettings,
  useVisitResults,
} from '../data/queries.ts'
import { TEMP_HIGH_C, TEMP_LOW_C, tempLevel } from '../data/thresholds.ts'
import type { CloseReason } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/charts/charts.css'
import './HouseholdDetailPage.css'

/** 보호자 확인 기준 (PRD 5장 S2-1, 6장 B4: 30분 동안 확인이 없으면 기관 단계). */
const GUARDIAN_ACK_LIMIT_MIN = 30

/** 이 화면이 보여 주는 시간 수 (지금 시간 포함). */
const HOURS = 24

/** 최근 방문 결과를 몇 건까지 보일지. */
const RECENT_VISITS = 5

const MINUTE_MS = 60 * 1000

/** 24칸 차트 아래 축 글자: 시작 시각부터 `stepHours` 간격으로 적고 마지막은 "지금". */
function hourAxisLabels(stepHours: number, now: Date): string[] {
  const startHour = (kstHour(now) + 1) % 24
  const labels: string[] = []
  for (let offset = 0; offset < HOURS; offset += stepHours) {
    labels.push(`${(startHour + offset) % 24}시`)
  }
  labels.push('지금')
  return labels
}

// ---------------------------------------------------------------------------
// 보호자 확인까지 걸린 시간
// ---------------------------------------------------------------------------

type AckSummary = {
  /** 카드 설명 (예: 09:30 알림 → 09:41 보호자2 확인). */
  description: string
  /** 걸린(또는 지금까지 지난) 분. 알림이 없으면 null. */
  minutes: number | null
  message: string
  hint: string
}

/** 보호자가 처음 남긴 확인·방문 요청·종료 기록. 담당자의 확인은 넣지 않는다 (I3 5절). */
function firstGuardianResponse(alert: AlertWithActions): AlertActionRow | undefined {
  return alert.alert_actions.find(
    (action) =>
      action.actor === 'member' &&
      ['acknowledged', 'visit_requested', 'closed'].includes(action.type) &&
      actorOf(action) === 'guardian',
  )
}

function summarizeAck(alert: AlertWithActions | undefined, now: Date): AckSummary {
  if (!alert) {
    return {
      description: '진행 중인 알림 없음',
      minutes: null,
      message: '지금 진행 중인 알림이 없어요.',
      hint: '알림이 생기면 보호자가 확인하기까지 걸린 시간을 보여 줍니다.',
    }
  }

  // 걸린 시간은 서버가 알림을 받은 시각부터 센다 (I3 5절).
  const raisedAt = `${formatWhen(alert.created_at, now)} 알림`
  const byGuardian = firstGuardianResponse(alert)

  if (!byGuardian) {
    const response = firstResponse(alert)
    const waited = minutesFrom(alert.created_at, now)
    return {
      description: `${raisedAt} → 아직 보호자 확인 없음 (${formatDuration(waited)}째)`,
      minutes: waited,
      message:
        alert.stage === 'agency'
          ? '보호자 확인이 아직 없고, 기관 단계 알림이에요.'
          : '보호자가 아직 확인하지 않았어요.',
      hint: response
        ? `${withSubjectParticle(response.name)} ${formatWhen(response.at, now)}에 확인했어요. 보호자에게도 전화해 상황을 확인해 보세요.`
        : '보호자에게 전화해 상황을 확인해 보세요.',
    }
  }

  const minutes = minutesFrom(alert.created_at, byGuardian.created_at)
  let message = `보호자가 ${GUARDIAN_ACK_LIMIT_MIN}분을 넘겨 확인했어요.`
  if (alert.stage === 'agency') {
    message = '보호자가 확인했어요. 기관에도 함께 알린 알림이에요.'
  } else if (minutes < GUARDIAN_ACK_LIMIT_MIN) {
    message = `${GUARDIAN_ACK_LIMIT_MIN}분 안에 확인해서 기관 단계로 넘어가지 않았어요.`
  }
  return {
    description: `${raisedAt} → ${formatWhen(byGuardian.created_at, now)} ${actorName(byGuardian)} 확인`,
    minutes,
    message,
    hint: '방문이 필요하면 보호자나 담당자가 방문 요청을 남깁니다.',
  }
}

const RING_SIZE = 116
const RING_THICKNESS = 12.76

/** 고리 가운데에 적는 값. 100분부터는 자리가 모자라 "8시간+"처럼 줄인다 (정확한 값은 카드 설명에 있다). */
function ringValue(minutes: number | null): string {
  if (minutes === null) return '—'
  return minutes < 100 ? `${minutes}분` : `${Math.floor(minutes / 60)}시간+`
}

/** 기준 시간(30분) 가운데 얼마나 걸렸는지 보여 주는 고리. 12시 방향에서 시계 방향으로 찬다. */
function AckRing({ minutes }: { minutes: number | null }) {
  const filled = minutes === null ? 0 : Math.min(minutes, GUARDIAN_ACK_LIMIT_MIN)
  const overLimit = minutes !== null && minutes >= GUARDIAN_ACK_LIMIT_MIN
  const data = [
    { name: '걸린 시간', value: filled, fill: overLimit ? 'var(--red-600)' : 'var(--chart-2)' },
    { name: '남은 기준', value: GUARDIAN_ACK_LIMIT_MIN - filled, fill: 'var(--muted)' },
  ]
  const summary =
    minutes === null
      ? '진행 중인 알림 없음'
      : `보호자 확인까지 ${formatDuration(minutes)} (기준 ${GUARDIAN_ACK_LIMIT_MIN}분)`

  return (
    <div
      className="donut-chart"
      style={{ width: RING_SIZE, height: RING_SIZE }}
      role="img"
      aria-label={summary}
    >
      <PieChart
        width={RING_SIZE}
        height={RING_SIZE}
        margin={{ top: 0, right: 0, bottom: 0, left: 0 }}
      >
        <Pie
          data={data}
          dataKey="value"
          nameKey="name"
          cx="50%"
          cy="50%"
          innerRadius={RING_SIZE / 2 - RING_THICKNESS}
          outerRadius={RING_SIZE / 2}
          startAngle={90}
          endAngle={-270}
          stroke="none"
          isAnimationActive={false}
        />
      </PieChart>
      <div className="donut-chart-center">
        <strong className="ack-ring-value">{ringValue(minutes)}</strong>
        <span className="ack-ring-limit">/ {GUARDIAN_ACK_LIMIT_MIN}분</span>
      </div>
    </div>
  )
}

// ---------------------------------------------------------------------------
// 실내 온도·습도
// ---------------------------------------------------------------------------

type EnvPoint = {
  index: number
  /** 그 시간의 평균. 기록이 없으면 null (그리지 않는다). */
  avg: number | null
  /** 그 시간의 [최저, 최고]. */
  range: [number, number] | null
}

type EnvSeries = {
  points: EnvPoint[]
  /** 24시간의 최저·최고 (시간별 최저의 최저, 최고의 최고). 기록이 없으면 null. */
  min: number | null
  max: number | null
}

/** 시간 칸에서 온도(또는 습도)의 [최저, 평균, 최고]를 꺼내 그래프용으로 만든다 (A1 설계 5.3절 A1-4). */
function envSeries(
  cells: HourCell[],
  pick: (row: HourlyActivityRow) => [number, number, number] | null,
): EnvSeries {
  const points = cells.map((cell, index): EnvPoint => {
    const stats = cell.row ? pick(cell.row) : null
    return stats
      ? { index, avg: stats[1], range: [stats[0], stats[2]] }
      : { index, avg: null, range: null }
  })
  const ranges = points.flatMap((point) => (point.range ? [point.range] : []))
  return {
    points,
    min: ranges.length > 0 ? Math.min(...ranges.map((range) => range[0])) : null,
    max: ranges.length > 0 ? Math.max(...ranges.map((range) => range[1])) : null,
  }
}

type EnvCardProps = {
  title: string
  description: string
  value: string
  valueClassName?: string
  /** 흉내 온도(시험 명령)로 만든 값인지. */
  simulated: boolean
  series: EnvSeries
  color: string
  /** 화면 읽기 도구용 차트 설명. */
  summary: string
  now: Date
}

/** 지금 값 + 24시간 흐름(시간별 평균선과 최저~최고 범위)을 보여 주는 카드. */
function EnvCard({
  title,
  description,
  value,
  valueClassName,
  simulated,
  series,
  color,
  summary,
  now,
}: EnvCardProps) {
  const { points, min, max } = series
  const hasData = min !== null && max !== null
  // 값이 거의 같아도 선이 바닥·천장에 붙지 않게 최소 폭을 둔다.
  const span = hasData ? Math.max(max - min, 0.5) : 1

  return (
    <Card className="env-card" gap={8}>
      <CardHeader title={title} description={description} />
      <p className={valueClassName ? `env-card-value ${valueClassName}` : 'env-card-value'}>
        {value}
        {simulated ? <span className="env-card-test">시험</span> : null}
      </p>
      {hasData ? (
        <div className="env-chart" role="img" aria-label={summary}>
          <ResponsiveContainer width="100%" height="100%">
            <ComposedChart data={points} margin={{ top: 2, right: 2, bottom: 0, left: 2 }}>
              <YAxis hide domain={[min - span * 0.3, max + span * 0.1]} />
              {/* 최저~최고 범위. 기록이 없는 시간은 비운다 (0으로 그리지 않는다). */}
              <Area
                type="monotone"
                dataKey="range"
                stroke="none"
                fill={color}
                fillOpacity={0.22}
                dot={false}
                activeDot={false}
                isAnimationActive={false}
              />
              <Line
                type="monotone"
                dataKey="avg"
                stroke={color}
                strokeWidth={2}
                // 앞뒤 시간에 기록이 없어 선이 이어지지 않는 값은 점으로 찍는다.
                dot={(dot) => {
                  const alone =
                    points[dot.index]?.avg !== null &&
                    (points[dot.index - 1]?.avg ?? null) === null &&
                    (points[dot.index + 1]?.avg ?? null) === null
                  return alone && dot.cx !== undefined && dot.cy !== undefined ? (
                    <circle key={dot.index} cx={dot.cx} cy={dot.cy} r={2} fill={color} />
                  ) : (
                    <g key={dot.index} />
                  )
                }}
                activeDot={false}
                isAnimationActive={false}
              />
            </ComposedChart>
          </ResponsiveContainer>
        </div>
      ) : (
        <p className="env-chart env-chart--empty">최근 24시간 기록이 없습니다.</p>
      )}
      <div className="hour-axis" aria-hidden="true">
        {hourAxisLabels(12, now).map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </Card>
  )
}

// ---------------------------------------------------------------------------
// 최근 24시간 움직임
// ---------------------------------------------------------------------------

/** 바탕을 칠하는 구간 [from, to). quiet = 움직임 없는 구간, none = 기록 없는 시간. */
type Shade = { from: number; to: number; kind: 'quiet' | 'none' }

/** 기록이 없어 움직임을 알 수 없는 시간인지 (A1 설계 5.3절 1·3·4·5행). */
function hasNoRecord(cell: HourCell, deviceOffline: boolean): boolean {
  if (cell.kind === 'no_record' || cell.kind === 'not_installed' || cell.kind === 'test') return true
  if (cell.kind === 'boundary') return cell.motion === null
  // 지금 시간은 "기록 없음"이라고 쓰지 않지만, 기기가 끊겨 있고 기록도 없으면 앞 구간과 이어서 칠한다.
  return cell.kind === 'in_progress' && cell.row === null && deviceOffline
}

/** 끝(지금)에서부터 이어지는 "움직임 없음" 시간의 시작 칸. 2시간 이상 이어질 때만 알려 준다. */
function trailingQuietStart(cells: HourCell[]): number | null {
  let end = cells.length
  // 지금 시간은 아직 진행 중이라, 움직임이 없으면 구간에 이어 붙이기만 한다.
  const current = cells[end - 1]
  if (current?.kind === 'in_progress') {
    if ((current.motion ?? 0) > 0) return null
    end -= 1
  }
  let start = end
  while (start > 0 && cells[start - 1].kind === 'no_motion') start -= 1
  return end - start >= 2 ? start : null
}

function shadesFor(cells: HourCell[], deviceOffline: boolean): Shade[] {
  const shades: Shade[] = []
  cells.forEach((cell, index) => {
    if (!hasNoRecord(cell, deviceOffline)) return
    const last = shades.at(-1)
    if (last && last.to === index) last.to = index + 1
    else shades.push({ from: index, to: index + 1, kind: 'none' })
  })
  const quietFrom = trailingQuietStart(cells)
  if (quietFrom !== null) shades.push({ from: quietFrom, to: cells.length, kind: 'quiet' })
  return shades
}

type MotionChartProps = {
  /** 시간 칸 24개. 왼쪽이 24시간 전, 오른쪽이 지금. */
  cells: HourCell[]
  shades: Shade[]
  summary: string
  now: Date
}

/** 시간별 막대 + 가로 눈금 5줄 + 조용한 구간·기록 없는 시간의 바탕. */
function MotionChart({ cells, shades, summary, now }: MotionChartProps) {
  // 가장 큰 막대가 높이의 90%까지 오게 한다.
  const scaleMax = Math.max(...cells.map((cell) => cell.motion ?? 0), 1) / 0.9

  return (
    <div className="motion-chart">
      <div className="motion-chart-plot" role="img" aria-label={summary}>
        {shades.map((shade) => (
          <div
            key={`${shade.kind}-${shade.from}`}
            className={`motion-chart-shade motion-chart-shade--${shade.kind}`}
            style={
              { '--from': shade.from, '--to': shade.to, '--slots': cells.length } as CSSProperties
            }
          />
        ))}
        {cells.map((cell) => (
          <span
            key={cell.hour.getTime()}
            className="motion-chart-slot"
            title={`${kstHour(cell.hour)}시 · ${cell.label}`}
          >
            {/* 기록이 없는 시간(null)은 0으로 그리지 않고 비운다. */}
            <span
              className="motion-chart-bar"
              style={{ height: `${((cell.motion ?? 0) / scaleMax) * 100}%` }}
            />
          </span>
        ))}
      </div>
      {/* 시간마다의 상태를 화면 읽기 도구에도 전한다. */}
      <ul className="visually-hidden">
        {cells.map((cell) => (
          <li key={cell.hour.getTime()}>
            {formatDateTime(cell.hour)} {cell.label}
          </li>
        ))}
      </ul>
      <div className="hour-axis" aria-hidden="true">
        {hourAxisLabels(3, now).map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </div>
  )
}

// ---------------------------------------------------------------------------
// 알림 진행
// ---------------------------------------------------------------------------

type Step = {
  key: string
  title: string
  done: boolean
  /** 끝난 시각. 아직이면 null. */
  time: string | null
  description: string
}

/** 알림이 생긴 때와 거의 같은 때(1분 안)의 기록인지. 이런 알림 보냄 기록은 "발생"에 묶어 쓴다. */
function isAtCreation(alert: AlertWithActions, action: AlertActionRow): boolean {
  return (
    Math.abs(new Date(action.created_at).getTime() - new Date(alert.created_at).getTime()) <
    MINUTE_MS
  )
}

/** 열린 알림의 "발생" 줄 설명: 무엇 때문에 생긴 알림인지. */
function raisedDescription(
  alert: AlertWithActions,
  household: HouseholdStatusRow,
  now: Date,
): string {
  switch (alert.kind) {
    case 'emergency':
      return '어르신이 기기의 비상 버튼을 눌렀어요'
    case 'no_response': {
      const asked = alert.check_started_at
        ? `${formatWhen(alert.check_started_at, now)}부터 기기가 물었지만 대답이 없었어요`
        : '기기가 물었지만 대답이 없었어요'
      // 열린 알림은 그 기기의 지금 마지막 움직임으로 센다 (I3 7절).
      // (닫힌 알림은 알림을 만들 때의 값 `alerts.last_motion_at`을 쓰지만, 이 화면은 열린 알림만 그린다.)
      const lastMotion = household.last_motion_at
      if (lastMotion === null) return asked
      return new Date(lastMotion) > new Date(alert.created_at)
        ? `${asked} · 알림 뒤 ${formatWhen(lastMotion, now)}에 움직임이 있었어요`
        : `${formatWhen(lastMotion, now)} 이후 ${formatDuration(minutesFrom(lastMotion, now))}째 움직임이 없고, ${asked}`
    }
    case 'temp_high':
      return `실내 온도가 ${TEMP_HIGH_C}°C 이상으로 이어졌어요`
    case 'temp_low':
      return `실내 온도가 ${TEMP_LOW_C}°C 이하로 이어졌어요`
    case 'offline': {
      const base = alert.occurred_at
        ? `${formatWhen(alert.occurred_at, now)}에 마지막으로 받은 뒤 연결이 끊겼어요`
        : '기기와 연결이 끊겼어요'
      return alert.check_started_at ? `${base} · 본인 확인 중에 끊겼어요` : base
    }
  }
}

/** 처리 기록 한 줄의 설명 (누가 했는지, 사유 등). */
function actionDescription(alert: AlertWithActions, action: AlertActionRow): string {
  const name = actorName(action)
  switch (action.type) {
    case 'notified_guardian':
      return '보호자 앱에 알림을 보냈어요'
    case 'notified_agency':
      return '기관 목록에 위험으로 올라왔어요'
    case 'acknowledged':
      return `${withSubjectParticle(name)} 확인함`
    case 'visit_requested':
      return actorOf(action) === 'staff'
        ? `${withSubjectParticle(name)} 방문하기로 함`
        : `${withSubjectParticle(name)} 방문을 요청함`
    case 'closed': {
      const reason = alert.close_reason ? `종료 사유: ${CLOSE_REASON_LABEL[alert.close_reason]}` : '알림이 끝남'
      return action.actor === 'system' ? `${reason} · 시스템이 닫음` : `${reason} · ${name}`
    }
    case 'visit_result':
      return `${withSubjectParticle(name)} 방문 결과를 남김`
    case 'emergency_repeated':
      return '비상 중에 버튼을 다시 눌렀어요'
    case 'temp_normal':
      return '실내 온도가 기준 안으로 돌아왔어요'
    case 'check_ok_late':
      return '어르신이 기기 버튼을 눌러 대답했어요'
    case 'reconnected':
      return '기기가 다시 보내기 시작했어요'
  }
}

/**
 * 열린 알림의 처리 순서. "발생" 다음에 서버의 처리 기록(`alert_actions`)을 시각 순으로 놓고,
 * 아직 일어나지 않은 단계(보호자 확인, 방문 요청, 종료)를 흐리게 덧붙인다 (PRD 5장).
 */
function buildSteps(
  alert: AlertWithActions,
  household: HouseholdStatusRow,
  now: Date,
): Step[] {
  const isNotification = (action: AlertActionRow) =>
    action.type === 'notified_guardian' || action.type === 'notified_agency'
  const atCreation = alert.alert_actions.filter(
    (action) => isNotification(action) && isAtCreation(alert, action),
  )
  const toGuardian = atCreation.some((action) => action.type === 'notified_guardian')
  const toAgency = atCreation.some((action) => action.type === 'notified_agency')
  let notified = ''
  if (toGuardian && toAgency) notified = '보호자와 기관에 알림을 보냄'
  else if (toGuardian) notified = '보호자에게 알림을 보냄'
  else if (toAgency) notified = '기관에 알림을 보냄'

  const steps: Step[] = [
    {
      key: 'created',
      title: '발생',
      done: true,
      time: formatRecent(alertTime(alert), now),
      description: [raisedDescription(alert, household, now), notified].filter(Boolean).join(' · '),
    },
    ...alert.alert_actions
      .filter((action) => !atCreation.includes(action))
      .map(
        (action, index): Step => ({
          key: `${action.type}-${action.created_at}-${index}`,
          title: actionLabel(action),
          done: true,
          time: formatRecent(action.created_at, now),
          description: actionDescription(alert, action),
        }),
      ),
  ]

  // 아직 일어나지 않은 단계.
  const waiting = alert.state === 'open' || alert.state === 'acknowledged'
  if (waiting && !firstGuardianResponse(alert)) {
    steps.push({
      key: 'pending-ack',
      title: '보호자 확인',
      done: false,
      time: null,
      description: '보호자가 앱에서 확인하면 표시돼요',
    })
  }
  if (waiting) {
    steps.push({
      key: 'pending-visit',
      title: '방문 요청',
      done: false,
      time: null,
      description: '방문이 필요하면 보호자나 담당자가 요청',
    })
  }
  if (alert.state !== 'closed') {
    steps.push({
      key: 'pending-close',
      title: '종료',
      done: false,
      time: null,
      description: '사유를 골라 종료하거나 방문 결과를 입력하면 끝나요',
    })
  }
  return steps
}

/** 알림 옆에 함께 보일 표시 (단계, 시험, 확인 중 끊김, 다시 연결됨). */
function alertNotes(alert: AlertWithActions): Note[] {
  const notes: Note[] = [
    { label: ALERT_STAGE_LABEL[alert.stage], tone: alert.stage === 'agency' ? 'danger' : 'neutral' },
  ]
  if (alert.test_mode) notes.push({ label: '시험', tone: 'neutral' })
  if (alert.kind === 'offline' && alert.check_started_at !== null) {
    notes.push({ label: '확인 중 끊김', tone: 'warn' })
  }
  if (isReconnectedButOpen(alert)) notes.push({ label: '다시 연결됨', tone: 'neutral' })
  return notes
}

type VisitButtonProps = {
  disabled: boolean
  onClick: () => void
  className?: string
}

function VisitButton({ disabled, onClick, className }: VisitButtonProps) {
  return (
    <button
      type="button"
      className={
        className ? `detail-button detail-button--primary ${className}` : 'detail-button detail-button--primary'
      }
      disabled={disabled}
      onClick={onClick}
    >
      <Icon name="square-pen" size={16} />
      방문 결과 입력
    </button>
  )
}

type AlertBlockProps = {
  alert: AlertWithActions
  household: HouseholdStatusRow
  now: Date
  /** 로그인한 담당자의 id (이미 확인을 남겼는지 볼 때 쓴다). */
  staffId: string
  /** 서버에 처리를 보내는 중 (단추를 막는다). */
  busy: boolean
  /** 이 알림의 처리에 실패했으면 그 까닭. */
  error: string | null
  onAck: () => void
  onRequestVisit: () => void
  onClose: (reason: CloseReason) => void
  onEnterVisit: () => void
}

/** 열린 알림 하나: 종류·상태, 처리 순서, 처리 단추. */
function AlertBlock({
  alert,
  household,
  now,
  staffId,
  busy,
  error,
  onAck,
  onRequestVisit,
  onClose,
  onEnterVisit,
}: AlertBlockProps) {
  const [reason, setReason] = useState<CloseReason | ''>('')
  const reasonId = useId()

  // 확인은 사람마다 한 번 남는다 (I3 6절).
  const ackedByMe = alert.alert_actions.some(
    (action) => action.type === 'acknowledged' && action.member_id === staffId,
  )
  const canRequestVisit = alert.state === 'open' || alert.state === 'acknowledged'
  const steps = buildSteps(alert, household, now)

  return (
    <div className="alert-block">
      <div className="alert-block-head">
        <AlertKindBadge kind={alert.kind} />
        <span className="alert-block-no">{formatAlertNo(alert.alert_no)}</span>
        <AlertStateBadge state={alert.state} label={alertStateLabel(alert)} />
        <NoteTags notes={alertNotes(alert)} />
      </div>
      {isReconnectedButOpen(alert) ? (
        <p className="alert-block-hint">
          기기가 다시 연결됐어요. 상황을 확인한 뒤 종료 사유를 골라 알림을 닫아 주세요.
        </p>
      ) : null}

      <ol className="progress-steps">
        {steps.map((step) => (
          <ProgressStep key={step.key} step={step} />
        ))}
      </ol>

      <div className="alert-actions">
        {ackedByMe ? null : (
          <button
            type="button"
            className="detail-button detail-button--outline detail-button--small"
            disabled={busy}
            onClick={onAck}
          >
            <Icon name="check" size={14} />
            확인했어요
          </button>
        )}
        {canRequestVisit ? (
          <button
            type="button"
            className="detail-button detail-button--outline detail-button--small"
            disabled={busy}
            onClick={onRequestVisit}
          >
            <Icon name="user-round" size={14} />
            방문 요청
          </button>
        ) : null}
        <div className="alert-close">
          <label className="visually-hidden" htmlFor={reasonId}>
            {formatAlertNo(alert.alert_no)} 종료 사유
          </label>
          <select
            id={reasonId}
            className="alert-close-select"
            value={reason}
            disabled={busy}
            onChange={(event) => setReason(event.target.value as CloseReason | '')}
          >
            <option value="">종료 사유 고르기</option>
            {CLOSE_REASONS.map((item) => (
              <option key={item} value={item}>
                {CLOSE_REASON_LABEL[item]}
              </option>
            ))}
          </select>
          <button
            type="button"
            className="detail-button detail-button--outline detail-button--small"
            disabled={busy || reason === ''}
            onClick={() => {
              if (reason !== '') onClose(reason)
            }}
          >
            종료
          </button>
        </div>
      </div>
      {error ? (
        <p className="alert-block-error" role="alert">
          <Icon name="triangle-alert" size={14} />
          {error}
        </p>
      ) : null}

      <hr className="progress-divider" />
      <VisitButton className="detail-button--block" disabled={busy} onClick={onEnterVisit} />
    </div>
  )
}

function ProgressStep({ step }: { step: Step }) {
  return (
    <li className={step.done ? 'progress-step progress-step--done' : 'progress-step'}>
      <span className="progress-step-mark">
        {step.done ? <Icon name="check" size={14} /> : null}
        <span className="visually-hidden">{step.done ? '완료' : '아직'}</span>
      </span>
      <div className="progress-step-body">
        <div className="progress-step-head">
          <strong>{step.title}</strong>
          <span>{step.time ?? '—'}</span>
        </div>
        <p>{step.description}</p>
      </div>
    </li>
  )
}

// ---------------------------------------------------------------------------
// 방문 결과 (결과 입력 대기, 최근 결과)
// ---------------------------------------------------------------------------

type VisitSectionProps = {
  /** 닫혔지만 방문 결과를 기다리는 알림. */
  waiting: AlertWithActions[]
  /** 최근 방문 결과와 그 알림 (최신 순). */
  recent: { result: VisitResultRow; alert: AlertWithActions }[]
  /** 방문 결과를 읽지 못했으면 그 까닭. */
  problem: string | null
  onEnterVisit: (alertId: string) => void
}

/**
 * 닫힌 알림의 방문 결과를 넣고, 넣은 결과를 다시 보는 곳 (I3 10절 18번).
 * 보호자가 먼저 닫은 알림에도 결과를 남길 수 있고, 결과를 넣어 닫힌 알림의 결과도 여기서 본다.
 */
function VisitSection({ waiting, recent, problem, onEnterVisit }: VisitSectionProps) {
  return (
    <Card className="detail-card" gap={12}>
      <CardHeader
        title="방문 결과"
        description={
          problem
            ? '결과 입력 대기 · 최근 결과'
            : `결과 입력 대기 ${waiting.length}건 · 최근 결과 ${recent.length}건`
        }
      />
      {problem ? (
        <p className="alert-block-error" role="alert">
          <Icon name="triangle-alert" size={14} />
          {problem}
        </p>
      ) : null}
      {waiting.length > 0 ? (
        <ul className="detail-visits" aria-label="방문 결과 입력 대기">
          {waiting.map((alert) => (
            <li key={alert.id} className="detail-visit">
              <AlertKindBadge kind={alert.kind} />
              <span className="detail-visit-main">
                {alert.test_mode ? '[시험] ' : ''}
                {formatAlertNo(alert.alert_no)} · {formatDateTime(alertTime(alert))} 발생 · 방문
                요청 뒤 종료됨
                {alert.close_reason
                  ? ` (종료 사유: ${CLOSE_REASON_LABEL[alert.close_reason]})`
                  : ''}{' '}
                · 방문 결과가 없어요
              </span>
              <button
                type="button"
                className="detail-button detail-button--outline detail-button--small"
                onClick={() => onEnterVisit(alert.id)}
              >
                <Icon name="square-pen" size={14} />
                방문 결과 입력
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      {recent.length > 0 ? (
        <ul className="detail-visits" aria-label="최근 방문 결과">
          {recent.map(({ result, alert }) => (
            <li key={result.alert_id} className="detail-visit detail-visit--result">
              <div className="detail-visit-main">
                <strong>
                  {formatDateTime(result.visited_at)} 방문 · {MET_WITH_LABEL[result.met_with]} ·{' '}
                  {CLOSE_REASON_LABEL[result.reason]}
                </strong>
                <span>
                  {alert.test_mode ? '[시험] ' : ''}
                  {formatAlertNo(alert.alert_no)} {ALERT_KIND_LABEL[alert.kind]} ·{' '}
                  {formatDateTime(alertTime(alert))} 발생
                  {/* 알림을 닫은 사유와 방문 결과가 다르면 둘 다 보인다 (I3 6절). */}
                  {alert.close_reason && alert.close_reason !== result.reason
                    ? ` · 알림 종료 사유는 ${CLOSE_REASON_LABEL[alert.close_reason]}`
                    : ''}
                  {result.notify_guardian ? ' · 보호자에게 결과 알림' : ''}
                </span>
                {result.memo ? <p className="detail-visit-memo">{result.memo}</p> : null}
              </div>
            </li>
          ))}
        </ul>
      ) : null}
    </Card>
  )
}

// ---------------------------------------------------------------------------
// 화면
// ---------------------------------------------------------------------------

type HouseholdDetailProps = {
  household: HouseholdStatusRow
  /** 이 가구의 알림 (최신 순, 닫힌 것 포함). */
  alerts: AlertWithActions[]
  /** 이 가구의 최근 24시간 활동. */
  activity: HourlyActivityRow[]
  /** 이 가구의 기기 배정 구간. */
  assignments: DeviceAssignmentRow[]
  /** 가구 상태를 방금 새로 고치지 못했는지. */
  refreshFailed: boolean
}

function HouseholdDetail({
  household,
  alerts,
  activity,
  assignments,
  refreshFailed,
}: HouseholdDetailProps) {
  const now = useNow()
  const staff = useStaff()
  const guardiansQuery = useGuardians(household.household_id)
  const guardians: Guardian[] = guardiansQuery.data ?? []
  const visitResultsQuery = useVisitResults()
  const deviceStatuses = useDeviceStatuses().data ?? []
  const { ack, requestVisit, close, submitVisitResult } = useAlertMutations()
  const settingsQuery = useHouseholdSettings(household.household_id)
  const updateSettings = useUpdateHouseholdSettings()

  const [contactShown, setContactShown] = useState(false)
  const [dialogAlertId, setDialogAlertId] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [settingsSaved, setSettingsSaved] = useState(false)
  const contactsId = useId()

  // ----- 알림 -----
  // 대표 알림을 먼저, 나머지는 최신 순 (받은 목록이 최신 순이다).
  const openAlerts = alerts
    .filter((alert) => alert.state !== 'closed')
    .sort(
      (a, b) =>
        Number(b.id === household.open_alert_id) - Number(a.id === household.open_alert_id),
    )
  const focusAlert = openAlerts[0]
  const alertIds = new Set(alerts.map((alert) => alert.id))
  const results = (visitResultsQuery.data ?? []).filter((result) => alertIds.has(result.alert_id))
  // 방문 결과를 아직 읽지 못했으면 어느 알림이 결과를 기다리는지 알 수 없다 (없다고 보지 않는다).
  const waitingClosed =
    visitResultsQuery.data === undefined
      ? []
      : awaitingVisitResult(alerts, results).filter((alert) => alert.state === 'closed')
  const visitResultsProblem =
    visitResultsQuery.data === undefined && visitResultsQuery.isError
      ? describeError(visitResultsQuery.error)
      : null
  const recentVisits = results
    .slice()
    .sort((a, b) => new Date(b.visited_at).getTime() - new Date(a.visited_at).getTime())
    .slice(0, RECENT_VISITS)
    .flatMap((result) => {
      const alert = alerts.find((item) => item.id === result.alert_id)
      return alert ? [{ result, alert }] : []
    })
  // 이름 줄의 "방문 결과 입력"이 여는 알림: 열린 알림이 먼저, 없으면 결과를 기다리는 닫힌 알림.
  const visitTarget = focusAlert ?? waitingClosed[0]
  const dialogAlert = alerts.find((alert) => alert.id === dialogAlertId)

  const busy = ack.isPending || requestVisit.isPending || close.isPending

  /** 앞서 실패한 처리의 표시를 지운다 (새 처리를 보내기 전에). */
  function resetActions() {
    ack.reset()
    requestVisit.reset()
    close.reset()
    setSaved(false)
  }

  function actionError(alertId: string): string | null {
    if (ack.isError && ack.variables === alertId) return describeError(ack.error)
    if (requestVisit.isError && requestVisit.variables === alertId) {
      return describeError(requestVisit.error)
    }
    if (close.isError && close.variables?.alertId === alertId) return describeError(close.error)
    return null
  }

  function openDialog(alertId: string) {
    resetActions()
    submitVisitResult.reset()
    setDialogAlertId(alertId)
  }

  // ----- 생활 시간 (F15) -----
  const settingsResult = settingsQuery.data
  let lifeState: LifeSettingsState = { kind: 'loading' }
  if (settingsResult === undefined) {
    if (settingsQuery.isError) lifeState = { kind: 'error', message: describeError(settingsQuery.error) }
  } else if (!settingsResult.ready) {
    lifeState = { kind: 'not_ready' }
  } else {
    lifeState = { kind: 'ready', settings: settingsResult.settings, editor: settingsResult.editor }
  }

  // ----- 기기 -----
  const offline = isDeviceOffline(household, now)
  // 움직임 없음 기준은 가구의 확인 시작 값이다 (생활 시간, 기본 8시간).
  const idleLimitMin = settingsResult?.ready
    ? settingsResult.settings.idle_limit_min
    : DEFAULT_IDLE_LIMIT_MIN
  // 시험 모드 기기에는 실제 판정값 글 대신 시험 모드임을 보인다 (I3 7절).
  const testMode =
    deviceStatuses.find((device) => device.device_id === household.device_id)?.test_mode === true
  const noMotionBasis = testMode ? '시험 모드 기준으로' : `${formatDuration(idleLimitMin)} 기준을 넘어`

  // ----- 온도·습도 -----
  const cells = hourCells(activity, assignments, HOURS, now)
  const temp = envSeries(cells, (row) => row.temp)
  const humidity = envSeries(cells, (row) => row.hum)
  // 기준과 견주는 글은 평균이 아니라 최저·최고로 만든다 (A1 설계 5.3절 A1-4).
  const tempNotes: string[] = []
  if (temp.min !== null && temp.min <= TEMP_LOW_C) tempNotes.push(`저온 기준(${TEMP_LOW_C}°C) 이하`)
  if (temp.max !== null && temp.max >= TEMP_HIGH_C) tempNotes.push(`고온 기준(${TEMP_HIGH_C}°C) 이상`)
  const tempNote = tempNotes.length > 0 ? tempNotes.join(' · ') : '기준 안'
  // 끊겼거나 센서 오류면 지금 값이 아니라 마지막으로 읽은 값이다.
  const staleNote =
    (offline || household.sensor_error_at !== null) && household.env_at
      ? ` · ${formatWhen(household.env_at, now)} 마지막 값`
      : ''
  const tempDescription =
    temp.min !== null && temp.max !== null
      ? `24시간 · ${temp.min.toFixed(1)}~${formatTemp(temp.max)} · ${tempNote}${staleNote}`
      : `24시간 · 기록 없음${staleNote}`
  const humidityDescription =
    humidity.min !== null && humidity.max !== null
      ? `24시간 · ${Math.round(humidity.min)}~${formatHumidity(humidity.max)}${staleNote}`
      : `24시간 · 기록 없음${staleNote}`

  // ----- 움직임 -----
  const motionSummary = summarizeCells(cells)
  const shades = shadesFor(cells, offline)
  const hasQuiet = shades.some((shade) => shade.kind === 'quiet')
  const hasNone = shades.some((shade) => shade.kind === 'none')
  // 빈 시간을 0으로 채우지 않고, 빠진 시간 수를 까닭과 함께 보인다 (A1 설계 5.3절 A1-3).
  const motionTotal = [
    motionSummary.motion === null ? '기록 없음' : `합계 ${motionSummary.motion}회`,
    ...(motionSummary.motion === null
      ? missingNotes(motionSummary).filter((note) => note.startsWith('시험'))
      : missingNotes(motionSummary)),
  ].join(' · ')

  const noResponseAlert = openAlerts.find((alert) => alert.kind === 'no_response')
  let motionNote: string | null = null
  if (household.device_id === null) {
    motionNote = '연결된 기기가 없어 움직임 기록이 없어요'
  } else if (household.last_seen_at === null) {
    motionNote = '기기에서 아직 아무 기록도 받지 못했어요'
  } else if (offline) {
    motionNote = `${formatWhen(household.last_seen_at, now)} 이후 수신 없음 · 연결이 끊긴 동안은 움직임을 알 수 없어요`
    if (household.check_started_at !== null) motionNote += ' · 본인 확인 중에 끊겼어요'
  } else if (hasQuiet && household.last_motion_at) {
    motionNote = `${formatWhen(household.last_motion_at, now)} 이후 움직임 없음`
    if (noResponseAlert) {
      motionNote += noResponseAlert.check_started_at
        ? ` · ${noMotionBasis} ${formatWhen(noResponseAlert.check_started_at, now)}에 확인 요청을 시작함`
        : ` · ${noMotionBasis} ${formatWhen(noResponseAlert.created_at, now)}에 알림이 생김`
    } else if (household.status === 'checking') {
      motionNote += ` · ${noMotionBasis} 기기가 본인 확인 중`
    }
  } else if (household.status === 'checking') {
    motionNote = testMode ? '기기가 본인 확인 중이에요 (시험 모드)' : '기기가 본인 확인 중이에요'
  }

  const ackSummary = summarizeAck(focusAlert, now)

  const meta = [
    household.device_id,
    household.last_seen_at ? `마지막 수신 ${formatRecent(household.last_seen_at, now)}` : null,
    guardians.map((guardian) => guardian.display_name ?? '보호자').join(', '),
  ]
    .filter(Boolean)
    .join(' · ')

  let progressDescription = '진행 중인 알림 없음'
  if (openAlerts.length === 1) {
    progressDescription = `${formatAlertNo(focusAlert.alert_no)} · ${ALERT_KIND_LABEL[focusAlert.kind]}`
  } else if (openAlerts.length > 1) {
    progressDescription = `열린 알림 ${openAlerts.length}건`
  }

  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록', to: '/' }, { label: household.alias }]}>
        <RefreshNote
          at={household.status_at}
          delayed={isServerDelayed(household.status_at, now)}
          failed={refreshFailed}
        />
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <div className="detail-title-row">
          <h2 className="detail-title">{household.alias}</h2>
          <StatusBadge status={household.status} />
          <NoteTags notes={householdNotes(household, now)} />
          <p className="detail-meta">{meta}</p>
          <div className="detail-title-spacer" />
          <button
            type="button"
            className="detail-button detail-button--outline"
            aria-expanded={contactShown}
            aria-controls={contactsId}
            onClick={() => setContactShown((shown) => !shown)}
          >
            <Icon name="phone" size={16} />
            보호자에게 전화
          </button>
          <VisitButton
            disabled={visitTarget === undefined || busy}
            onClick={() => {
              if (visitTarget) openDialog(visitTarget.id)
            }}
          />
        </div>

        {contactShown ? (
          <div id={contactsId} className="detail-contacts">
            {guardiansQuery.isError ? (
              <p role="alert">{describeError(guardiansQuery.error)}</p>
            ) : guardiansQuery.data === undefined ? (
              <p role="status">보호자 연락처를 불러오는 중이에요…</p>
            ) : guardians.length === 0 ? (
              <p>연결된 보호자가 없어요.</p>
            ) : (
              <ul aria-label="보호자 연락처">
                {guardians.map((guardian) => (
                  <li key={guardian.member_id}>
                    <strong>{guardian.display_name ?? '보호자'}</strong>
                    {guardian.phone ? (
                      <a href={`tel:${guardian.phone}`}>{formatPhone(guardian.phone)}</a>
                    ) : (
                      <span>연락처가 등록되지 않았어요</span>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </div>
        ) : null}

        <div className="detail-row">
          <Card className="detail-card">
            <CardHeader title="보호자 확인까지 걸린 시간" description={ackSummary.description} />
            <div className="ack-body">
              <AckRing minutes={ackSummary.minutes} />
              <div className="ack-text">
                <p className="ack-message">{ackSummary.message}</p>
                <p className="ack-hint">{ackSummary.hint}</p>
              </div>
            </div>
          </Card>

          <EnvCard
            title="실내 온도"
            description={tempDescription}
            value={formatTemp(household.temp_c)}
            valueClassName={`env-card-value--${tempLevel(household.temp_c)}`}
            simulated={household.env_simulated === true}
            series={temp}
            color="var(--chart-1)"
            summary={
              temp.min !== null && temp.max !== null
                ? `최근 24시간 실내 온도 ${temp.min.toFixed(1)}~${formatTemp(temp.max)} (시간별 평균과 최저~최고)`
                : '최근 24시간 실내 온도 기록 없음'
            }
            now={now}
          />

          <EnvCard
            title="습도"
            description={humidityDescription}
            value={formatHumidity(household.humidity)}
            simulated={household.env_simulated === true}
            series={humidity}
            color="var(--chart-3)"
            summary={
              humidity.min !== null && humidity.max !== null
                ? `최근 24시간 습도 ${Math.round(humidity.min)}~${formatHumidity(humidity.max)} (시간별 평균과 최저~최고)`
                : '최근 24시간 습도 기록 없음'
            }
            now={now}
          />
        </div>

        <div className="detail-row">
          <Card className="detail-card" gap={10}>
            <CardHeader title="최근 24시간 움직임" description={`시간별 감지 횟수 · ${motionTotal}`}>
              <LegendItem color="var(--chart-2)" label="움직임" />
              {hasQuiet ? <LegendItem color="var(--amber-200)" label="움직임 없는 구간" /> : null}
              {hasNone ? <LegendItem color="var(--zinc-300)" label="기록 없는 시간" /> : null}
            </CardHeader>
            <MotionChart
              cells={cells}
              shades={shades}
              summary={
                motionSummary.motion === null
                  ? '최근 24시간 움직임 기록 없음'
                  : `최근 24시간 움직임 감지 ${motionTotal}`
              }
              now={now}
            />
            {motionNote ? (
              <p className="motion-note">
                <Icon name="clock" size={14} />
                {motionNote}
              </p>
            ) : null}
          </Card>

          <Card className="progress-card" gap={14}>
            <CardHeader title="알림 진행" description={progressDescription} />
            {openAlerts.length > 0 ? (
              openAlerts.map((alert) => (
                <AlertBlock
                  key={alert.id}
                  alert={alert}
                  household={household}
                  now={now}
                  staffId={staff.id}
                  busy={busy}
                  error={actionError(alert.id)}
                  onAck={() => {
                    resetActions()
                    ack.mutate(alert.id)
                  }}
                  onRequestVisit={() => {
                    resetActions()
                    requestVisit.mutate(alert.id)
                  }}
                  onClose={(reason) => {
                    resetActions()
                    close.mutate({ alertId: alert.id, reason })
                  }}
                  onEnterVisit={() => openDialog(alert.id)}
                />
              ))
            ) : (
              <>
                <p className="progress-empty">지금 진행 중인 알림이 없습니다.</p>
                <hr className="progress-divider" />
                <VisitButton
                  className="detail-button--block"
                  disabled={visitTarget === undefined}
                  onClick={() => {
                    if (visitTarget) openDialog(visitTarget.id)
                  }}
                />
              </>
            )}
            {saved ? (
              <p className="progress-saved" role="status">
                방문 결과를 저장했어요.
              </p>
            ) : null}
          </Card>
        </div>

        <div className="detail-row">
          <LifeSettingsCard
            householdId={household.household_id}
            state={lifeState}
            now={now}
            saved={settingsSaved}
            onEdit={() => {
              updateSettings.reset()
              setSettingsSaved(false)
              setSettingsOpen(true)
            }}
            onRetry={() => void settingsQuery.refetch()}
          />
        </div>

        {waitingClosed.length > 0 || recentVisits.length > 0 || visitResultsProblem ? (
          <div className="detail-row">
            <VisitSection
              waiting={waitingClosed}
              recent={recentVisits}
              problem={visitResultsProblem}
              onEnterVisit={openDialog}
            />
          </div>
        ) : null}
      </main>

      {dialogAlert ? (
        <VisitResultDialog
          open
          household={household}
          alert={dialogAlert}
          guardians={guardians}
          now={now}
          saving={submitVisitResult.isPending}
          error={submitVisitResult.isError ? describeError(submitVisitResult.error) : null}
          onClose={() => setDialogAlertId(null)}
          onSave={(input) => {
            submitVisitResult.mutate(input, {
              onSuccess: () => {
                setDialogAlertId(null)
                setSaved(true)
              },
            })
          }}
        />
      ) : null}

      {settingsOpen && settingsResult?.ready ? (
        <LifeSettingsDialog
          open
          alias={household.alias}
          settings={settingsResult.settings}
          now={now}
          saving={updateSettings.isPending}
          error={updateSettings.isError ? describeError(updateSettings.error) : null}
          onClose={() => setSettingsOpen(false)}
          onSave={(input) => {
            updateSettings.mutate(input, {
              onSuccess: () => {
                setSettingsOpen(false)
                setSettingsSaved(true)
              },
            })
          }}
        />
      ) : null}
    </>
  )
}

/** 가구를 아직 읽지 못했거나 찾지 못했을 때의 틀. */
function DetailShell({ children }: { children: ReactNode }) {
  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록', to: '/' }, { label: '가구 상세' }]}>
        <RefreshNote />
      </PageHeader>
      <main className="page-content">
        <EmergencyNotice />
        {children}
      </main>
    </>
  )
}

/** D3 가구 상세 (PRD F6). 알림 진행과 최근 24시간 흐름을 본다. */
function HouseholdDetailPage() {
  const { householdId = '' } = useParams()
  const statusQuery = useHouseholdStatuses()
  const alertsQuery = useAlerts()
  const activityQuery = useHourlyActivity(HOURS, householdId)
  const assignmentsQuery = useDeviceAssignments()

  const household = statusQuery.data?.find((row) => row.household_id === householdId)
  const alerts = alertsQuery.data
  const activity = activityQuery.data
  const assignments = assignmentsQuery.data

  // 담당하지 않는 가구는 서버가 주지 않으므로 여기서도 "찾을 수 없음"이다.
  if (statusQuery.data !== undefined && !household) {
    return (
      <DetailShell>
        <p>
          가구를 찾을 수 없어요.{' '}
          <Link className="detail-back-link" to="/">
            가구 목록으로 돌아가기
          </Link>
        </p>
      </DetailShell>
    )
  }

  if (!household || !alerts || !activity || !assignments) {
    return (
      <DetailShell>
        <LoadGate queries={[statusQuery, alertsQuery, activityQuery, assignmentsQuery]}>
          {null}
        </LoadGate>
      </DetailShell>
    )
  }

  // 다른 가구로 옮기면 입력하던 상태가 남지 않게 key로 새로 그린다.
  return (
    <HouseholdDetail
      key={household.household_id}
      household={household}
      alerts={alerts.filter((alert) => alert.household_id === householdId)}
      activity={activity.filter((row) => row.household_id === householdId)}
      assignments={assignments.filter((item) => item.household_id === householdId)}
      refreshFailed={statusQuery.isError}
    />
  )
}

export default HouseholdDetailPage

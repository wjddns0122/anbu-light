import { useState, type CSSProperties, type ReactNode } from 'react'
import { Link, useParams } from 'react-router-dom'
import { Area, AreaChart, Pie, PieChart, ResponsiveContainer, YAxis } from 'recharts'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import StatusBadge from '../components/StatusBadge.tsx'
import VisitResultDialog, { type VisitResult } from '../components/VisitResultDialog.tsx'
import { ALERT_KIND_LABEL, CLOSE_REASON_LABEL } from '../data/alert-labels.ts'
import { formatHourMinute, formatHumidity, formatTemp, formatTime } from '../data/format.ts'
import { envHistoryFor, lastSeenHourIndex } from '../data/mock-household-detail.ts'
import { alerts, findHousehold, hourlyMotion, now } from '../data/mock.ts'
import { TEMP_HIGH_C, TEMP_LOW_C, tempLevel } from '../data/thresholds.ts'
import type { Alert, Household } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/charts/charts.css'
import './HouseholdDetailPage.css'

/** 보호자 확인 기준 (PRD 5장 S2-1, 6장 B4: 30분 동안 확인이 없으면 기관 단계). */
const GUARDIAN_ACK_LIMIT_MIN = 30

/** 움직임 없음 기준 (PRD 5장 S2: 낮에 8시간). 개인 기준값(A2)이 생기면 서버 값으로 바꾼다. */
const NO_MOTION_LIMIT_HOURS = 8

const MINUTE_MS = 60 * 1000

/** 지금 시간대가 몇 시인지 (한국 시간). */
function currentHour(): number {
  return Number(formatHourMinute(now).slice(0, 2))
}

/** 24칸 차트 아래 축 글자: 시작 시각부터 `stepHours` 간격으로 적고 마지막은 "지금". */
function hourAxisLabels(stepHours: number): string[] {
  const startHour = (currentHour() + 1) % 24
  const labels: string[] = []
  for (let offset = 0; offset < 24; offset += stepHours) {
    labels.push(`${(startHour + offset) % 24}시`)
  }
  labels.push('지금')
  return labels
}

/** 이름 뒤에 "이/가"를 붙인다. 숫자로 끝나는 별칭(보호자2)도 읽는 소리에 맞춘다. */
function withSubjectParticle(name: string): string {
  const last = name.at(-1) ?? ''
  const code = last.charCodeAt(0)
  let hasFinalConsonant = false
  if (code >= 0xac00 && code <= 0xd7a3) {
    hasFinalConsonant = (code - 0xac00) % 28 !== 0
  } else if (last >= '0' && last <= '9') {
    // 영, 일, 삼, 육, 칠, 팔은 받침이 있다.
    hasFinalConsonant = '013678'.includes(last)
  }
  return `${name}${hasFinalConsonant ? '이' : '가'}`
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

function summarizeAck(alert: Alert | undefined): AckSummary {
  if (!alert) {
    return {
      description: '진행 중인 알림 없음',
      minutes: null,
      message: '지금 진행 중인 알림이 없어요.',
      hint: '알림이 생기면 보호자가 확인하기까지 걸린 시간을 보여 줍니다.',
    }
  }

  const createdAt = new Date(alert.created_at).getTime()
  const raisedAt = `${formatHourMinute(alert.created_at)} 알림`
  const acknowledged = alert.actions.find((action) => action.type === 'acknowledged')

  if (!acknowledged) {
    return {
      description: `${raisedAt} → 아직 확인 없음`,
      minutes: Math.floor((now.getTime() - createdAt) / MINUTE_MS),
      message:
        alert.stage === 'agency'
          ? '보호자 확인이 아직 없고, 기관 단계 알림이에요.'
          : '보호자가 아직 확인하지 않았어요.',
      hint: '보호자에게 전화해 상황을 확인해 보세요.',
    }
  }

  const minutes = Math.floor((new Date(acknowledged.at).getTime() - createdAt) / MINUTE_MS)
  let message = `보호자가 ${GUARDIAN_ACK_LIMIT_MIN}분을 넘겨 확인했어요.`
  if (alert.stage === 'agency') {
    message = '보호자가 확인했어요. 기관에도 함께 알린 알림이에요.'
  } else if (minutes < GUARDIAN_ACK_LIMIT_MIN) {
    message = `${GUARDIAN_ACK_LIMIT_MIN}분 안에 확인해서 기관 단계로 넘어가지 않았어요.`
  }
  return {
    description: `${raisedAt} → ${formatHourMinute(acknowledged.at)} ${acknowledged.by} 확인`,
    minutes,
    message,
    hint: '방문이 필요하면 보호자가 방문 요청을 보냅니다.',
  }
}

const RING_SIZE = 116
const RING_THICKNESS = 12.76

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
      : `보호자 확인까지 ${minutes}분 (기준 ${GUARDIAN_ACK_LIMIT_MIN}분)`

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
        <strong className="ack-ring-value">{minutes === null ? '—' : `${minutes}분`}</strong>
        <span className="ack-ring-limit">/ {GUARDIAN_ACK_LIMIT_MIN}분</span>
      </div>
    </div>
  )
}

// ---------------------------------------------------------------------------
// 실내 온도·습도
// ---------------------------------------------------------------------------

type EnvCardProps = {
  title: string
  description: string
  value: string
  valueClassName?: string
  /** 시간별 값 (없는 시간은 null). */
  values: (number | null)[]
  color: string
  /** 화면 읽기 도구용 차트 설명. */
  summary: string
}

/** 지금 값 + 24시간 흐름을 보여 주는 카드. */
function EnvCard({
  title,
  description,
  value,
  valueClassName,
  values,
  color,
  summary,
}: EnvCardProps) {
  const known = values.filter((item): item is number => item !== null)
  const min = Math.min(...known)
  const max = Math.max(...known)
  // 값이 거의 같아도 선이 바닥·천장에 붙지 않게 최소 폭을 둔다.
  const range = Math.max(max - min, 0.5)
  const data = values.map((item, index) => ({ index, value: item }))

  return (
    <Card className="env-card" gap={8}>
      <CardHeader title={title} description={description} />
      <p className={valueClassName ? `env-card-value ${valueClassName}` : 'env-card-value'}>
        {value}
      </p>
      {known.length > 0 ? (
        <div className="env-chart" role="img" aria-label={summary}>
          <ResponsiveContainer width="100%" height="100%">
            <AreaChart data={data} margin={{ top: 2, right: 0, bottom: 0, left: 0 }}>
              <YAxis hide domain={[min - range * 0.3, max + range * 0.1]} />
              {/* 0.1 단위 값이 계단처럼 보이지 않게 흐름만 부드럽게 그린다. */}
              <Area
                type="basis"
                dataKey="value"
                stroke={color}
                strokeWidth={2}
                fill={color}
                fillOpacity={0.22}
                dot={false}
                activeDot={false}
                isAnimationActive={false}
              />
            </AreaChart>
          </ResponsiveContainer>
        </div>
      ) : (
        <p className="env-chart env-chart--empty">최근 24시간 기록이 없습니다.</p>
      )}
      <div className="hour-axis" aria-hidden="true">
        {hourAxisLabels(12).map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </Card>
  )
}

// ---------------------------------------------------------------------------
// 최근 24시간 움직임
// ---------------------------------------------------------------------------

type MotionChartProps = {
  /** 시간별 감지 횟수 24개. 왼쪽이 24시간 전, 오른쪽이 지금. */
  values: number[]
  /** 이 칸부터 끝까지 바탕을 칠한다 (움직임·기록이 없는 구간). 없으면 null. */
  quietFrom: number | null
  summary: string
}

/** 시간별 막대 + 가로 눈금 5줄 + 조용한 구간 바탕. */
function MotionChart({ values, quietFrom, summary }: MotionChartProps) {
  // 가장 큰 막대가 높이의 90%까지 오게 한다.
  const scaleMax = Math.max(...values, 1) / 0.9

  return (
    <div className="motion-chart" role="img" aria-label={summary}>
      <div className="motion-chart-plot">
        {quietFrom === null ? null : (
          <div
            className="motion-chart-quiet"
            style={{ '--quiet-from': quietFrom, '--slots': values.length } as CSSProperties}
          />
        )}
        {values.map((value, index) => (
          // 시간 순서가 곧 정체성이라 index를 key로 쓴다.
          <span
            key={index}
            className="motion-chart-bar"
            style={{ height: `${(value / scaleMax) * 100}%` }}
          />
        ))}
      </div>
      <div className="hour-axis">
        {hourAxisLabels(3).map((label) => (
          <span key={label}>{label}</span>
        ))}
      </div>
    </div>
  )
}

/** 끝에서부터 이어지는 0의 시작 칸. 2칸 이상 이어질 때만 알려 준다. */
function trailingQuietStart(values: number[]): number | null {
  let start = values.length
  while (start > 0 && values[start - 1] === 0) start -= 1
  return values.length - start >= 2 ? start : null
}

// ---------------------------------------------------------------------------
// 알림 진행
// ---------------------------------------------------------------------------

type Step = {
  key: string
  title: string
  done: boolean
  /** 끝난 시각 ("09:30:00"). 아직이면 null. */
  time: string | null
  description: string
}

/** 알림 상태 순서 (PRD 5장): 발생 → 확인함 → (방문 요청) → 종료. */
function buildSteps(alert: Alert, visitResult: VisitResult | null): Step[] {
  const find = (type: string) => alert.actions.find((action) => action.type === type)
  const acknowledged = find('acknowledged')
  const visitRequested = find('visit_requested')
  const closed = find('closed')
  const notifiedAgency = find('notified_agency') !== undefined

  let closeStep: Step = {
    key: 'closed',
    title: '종료',
    done: false,
    time: null,
    description: '방문 결과를 입력하면 끝나요',
  }
  if (visitResult) {
    closeStep = {
      ...closeStep,
      done: true,
      time: formatTime(now),
      description: `방문 결과: ${CLOSE_REASON_LABEL[visitResult.reason]}`,
    }
  } else if (alert.state === 'closed') {
    const reason = alert.close_reason ? CLOSE_REASON_LABEL[alert.close_reason] : null
    closeStep = {
      ...closeStep,
      done: true,
      time: alert.closed_at ? formatTime(alert.closed_at) : null,
      description: reason ? `종료 사유: ${reason}` : '알림이 끝남',
    }
    if (closed && !alert.closed_at) closeStep.time = formatTime(closed.at)
  }

  return [
    {
      key: 'created',
      title: '발생',
      done: true,
      time: formatTime(alert.created_at),
      description: notifiedAgency
        ? '시스템이 보호자와 기관에 알림을 보냄'
        : '시스템이 보호자에게 알림을 보냄',
    },
    {
      key: 'acknowledged',
      title: '보호자 확인',
      done: acknowledged !== undefined,
      time: acknowledged ? formatTime(acknowledged.at) : null,
      description: acknowledged
        ? `${withSubjectParticle(acknowledged.by)} 확인함`
        : '보호자가 앱에서 확인하면 표시돼요',
    },
    {
      key: 'visit_requested',
      title: '방문 요청',
      done: visitRequested !== undefined,
      time: visitRequested ? formatTime(visitRequested.at) : null,
      description: visitRequested
        ? `${withSubjectParticle(visitRequested.by)} 방문을 요청함`
        : '방문이 필요하면 보호자가 요청',
    },
    closeStep,
  ]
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

// ---------------------------------------------------------------------------
// 화면
// ---------------------------------------------------------------------------

type HouseholdDetailProps = {
  household: Household
}

function HouseholdDetail({ household }: HouseholdDetailProps) {
  const [dialogOpen, setDialogOpen] = useState(false)
  const [visitResult, setVisitResult] = useState<VisitResult | null>(null)

  const alert = household.open_alert_id
    ? alerts.find((item) => item.id === household.open_alert_id)
    : undefined
  const guardian = household.guardians[0]
  const offline = household.status === 'offline'
  const canEnterVisit = alert !== undefined && visitResult === null

  const ack = summarizeAck(alert)

  // 온도·습도
  const env = envHistoryFor(household)
  const temps = env.temp.filter((item): item is number => item !== null)
  const humidities = env.humidity.filter((item): item is number => item !== null)
  const tempMin = Math.min(...temps)
  const tempMax = Math.max(...temps)
  let tempNote = '기준 안'
  if (tempMin <= TEMP_LOW_C) tempNote = `저온 기준(${TEMP_LOW_C}°C) 이하`
  else if (tempMax >= TEMP_HIGH_C) tempNote = `고온 기준(${TEMP_HIGH_C}°C) 이상`
  const staleNote = offline ? ` · ${formatHourMinute(household.env.at)} 마지막 값` : ''
  const tempDescription =
    temps.length > 0
      ? `24시간 · ${tempMin.toFixed(1)}~${formatTemp(tempMax)} · ${tempNote}${staleNote}`
      : '24시간 · 기록 없음'
  const humidityDescription =
    humidities.length > 0
      ? `24시간 · ${Math.round(Math.min(...humidities))}~${formatHumidity(Math.max(...humidities))}${staleNote}`
      : '24시간 · 기록 없음'

  // 움직임
  const motion = hourlyMotion[household.id] ?? []
  const motionTotal = motion.reduce((sum, value) => sum + value, 0)
  const lastSeenIndex = lastSeenHourIndex(household)
  const quietFrom = offline
    ? lastSeenIndex + 1 < motion.length
      ? Math.max(0, lastSeenIndex + 1)
      : null
    : trailingQuietStart(motion)
  const quietLabel = offline ? '기록 없는 구간' : '움직임 없는 구간'

  let motionNote: string | null = null
  if (offline) {
    motionNote = `${formatHourMinute(household.last_seen_at)} 이후 수신 없음 · 연결이 끊긴 동안은 움직임을 알 수 없어요`
  } else if (quietFrom !== null) {
    motionNote = `${formatHourMinute(household.last_motion_at)} 이후 움직임 없음`
    if (alert?.kind === 'no_response') {
      motionNote += ` · ${NO_MOTION_LIMIT_HOURS}시간 기준을 넘어 ${formatHourMinute(alert.created_at)}에 확인 요청을 시작함`
    } else if (household.status === 'checking') {
      motionNote += ` · ${NO_MOTION_LIMIT_HOURS}시간 기준을 넘어 기기가 본인 확인 중`
    }
  }

  const steps = alert ? buildSteps(alert, visitResult) : []

  const meta = [
    household.device_id,
    `마지막 수신 ${formatTime(household.last_seen_at)}`,
    guardian?.name,
  ]
    .filter(Boolean)
    .join(' · ')

  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록', to: '/' }, { label: household.alias }]}>
        <RefreshNote />
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <div className="detail-title-row">
          <h2 className="detail-title">{household.alias}</h2>
          <StatusBadge status={household.status} />
          <p className="detail-meta">{meta}</p>
          <div className="detail-title-spacer" />
          {guardian ? (
            <a className="detail-button detail-button--outline" href={`tel:${guardian.phone}`}>
              <Icon name="phone" size={16} />
              보호자에게 전화
            </a>
          ) : null}
          <VisitButton disabled={!canEnterVisit} onClick={() => setDialogOpen(true)} />
        </div>

        <div className="detail-row">
          <Card className="detail-card">
            <CardHeader title="보호자 확인까지 걸린 시간" description={ack.description} />
            <div className="ack-body">
              <AckRing minutes={ack.minutes} />
              <div className="ack-text">
                <p className="ack-message">{ack.message}</p>
                <p className="ack-hint">{ack.hint}</p>
              </div>
            </div>
          </Card>

          <EnvCard
            title="실내 온도"
            description={tempDescription}
            value={formatTemp(household.env.temp_c)}
            valueClassName={`env-card-value--${tempLevel(household.env.temp_c)}`}
            values={env.temp}
            color="var(--chart-1)"
            summary={`최근 24시간 실내 온도 ${tempMin.toFixed(1)}~${formatTemp(tempMax)}`}
          />

          <EnvCard
            title="습도"
            description={humidityDescription}
            value={formatHumidity(household.env.humidity)}
            values={env.humidity}
            color="var(--chart-3)"
            summary={`최근 24시간 습도 ${Math.round(Math.min(...humidities))}~${formatHumidity(Math.max(...humidities))}`}
          />
        </div>

        <div className="detail-row">
          <Card className="detail-card" gap={10}>
            <CardHeader title="최근 24시간 움직임" description="시간별 감지 횟수 · 예시">
              <LegendItem color="var(--chart-2)" label="움직임" />
              {quietFrom === null ? null : (
                <LegendItem color="var(--amber-200)" label={quietLabel} />
              )}
            </CardHeader>
            <MotionChart
              values={motion}
              quietFrom={quietFrom}
              summary={`최근 24시간 움직임 감지 ${motionTotal}회`}
            />
            {motionNote ? (
              <p className="motion-note">
                <Icon name="clock" size={14} />
                {motionNote}
              </p>
            ) : null}
          </Card>

          <Card className="progress-card" gap={14}>
            <CardHeader
              title="알림 진행"
              description={
                alert ? `${alert.id} · ${ALERT_KIND_LABEL[alert.kind]}` : '진행 중인 알림 없음'
              }
            />
            {alert ? (
              <ol className="progress-steps">
                {steps.map((step) => (
                  <ProgressStep key={step.key} step={step} />
                ))}
              </ol>
            ) : (
              <p className="progress-empty">지금 진행 중인 알림이 없습니다.</p>
            )}
            {visitResult ? (
              <p className="progress-saved" role="status">
                방문 결과를 저장했어요. 아직 서버에 연결되지 않아 새로 고치면 사라집니다.
              </p>
            ) : null}
            <hr className="progress-divider" />
            <VisitButton
              className="detail-button--block"
              disabled={!canEnterVisit}
              onClick={() => setDialogOpen(true)}
            />
          </Card>
        </div>
      </main>

      {alert ? (
        <VisitResultDialog
          open={dialogOpen}
          household={household}
          alert={alert}
          onClose={() => setDialogOpen(false)}
          onSave={(result) => {
            setVisitResult(result)
            setDialogOpen(false)
          }}
        />
      ) : null}
    </>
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

function NotFound(): ReactNode {
  return (
    <>
      <PageHeader crumbs={[{ label: '가구 목록', to: '/' }, { label: '가구 상세' }]}>
        <RefreshNote />
      </PageHeader>
      <main className="page-content">
        <EmergencyNotice />
        <p>
          가구를 찾을 수 없습니다.{' '}
          <Link className="detail-back-link" to="/">
            가구 목록으로 돌아가기
          </Link>
        </p>
      </main>
    </>
  )
}

/** D3 가구 상세 (PRD F6). 알림 진행과 최근 24시간 흐름을 본다. */
function HouseholdDetailPage() {
  const { householdId } = useParams()
  const household = householdId ? findHousehold(householdId) : undefined

  if (!household) return <NotFound />

  // 다른 가구로 옮기면 입력하던 상태가 남지 않게 key로 새로 그린다.
  return <HouseholdDetail key={household.id} household={household} />
}

export default HouseholdDetailPage

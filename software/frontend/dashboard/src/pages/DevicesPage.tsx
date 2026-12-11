import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Card, CardHeader, LegendItem } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import SignalBars from '../components/SignalBars.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import UptimeStrip, { type LinkState } from '../components/charts/UptimeStrip.tsx'
import {
  NO_MOTION_HOURS,
  OFFLINE_STEP_MINUTES,
  addMinutes,
  formatDuration,
  minutesBetween,
  wifiSignalLevel,
} from '../data/device-rules.ts'
import { formatHourMinute, formatHumidity, formatTemp, formatTime } from '../data/format.ts'
import { LATEST_FIRMWARE, deviceRows, pilot, type DeviceRow } from '../data/mock-devices.ts'
import { now } from '../data/mock.ts'
import { STATUS_ICON, STATUS_LABEL } from '../data/status.ts'
import { tempLevel } from '../data/thresholds.ts'
import type { HouseholdStatus } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/DataTable.css'
import './DevicesPage.css'

const LINK_LEGEND: { state: LinkState; label: string; color: string }[] = [
  { state: 'up', label: '연결', color: 'var(--green-500)' },
  { state: 'late', label: '늦음', color: 'var(--amber-500)' },
  { state: 'down', label: '끊김', color: 'var(--zinc-300)' },
]

const GUARDIAN_CHECKLIST = [
  '플러그가 꽂혀 있는지',
  '공유기가 켜져 있는지',
  '정전·이사·장기 외출은 아닌지',
]

/** 보조사 "은/는". 별칭이 받침으로 끝나면 "은"을 붙인다 (예: 월계동 C는). */
function topicParticle(word: string): string {
  const last = word.trim().slice(-1)
  const code = last.charCodeAt(0)
  if (code >= 0xac00 && code <= 0xd7a3) return (code - 0xac00) % 28 === 0 ? '는' : '은'
  // 받침 소리로 끝나는 글자: 엘·엠·엔·알, 영·일·삼·육·칠·팔
  return 'LMNRlmnr013678'.includes(last) ? '은' : '는'
}

/** "최근 24시간 중 연결 20시간, 늦음 0시간, 끊김 4시간" */
function linkSummary(states: LinkState[]): string {
  const parts = LINK_LEGEND.map(
    (item) => `${item.label} ${states.filter((state) => state === item.state).length}시간`,
  )
  return `최근 ${states.length}시간 중 ${parts.join(', ')}`
}

/** 표와 카드에 넣는 작은 상태 배지. 색 + 아이콘 + 글자를 함께 쓴다. */
function DeviceStatusChip({ status }: { status: HouseholdStatus }) {
  return (
    <span className={`device-chip device-chip--${status}`}>
      <Icon name={STATUS_ICON[status]} size={12} />
      {STATUS_LABEL[status]}
    </span>
  )
}

type OfflineDeviceCardProps = {
  row: DeviceRow
  requested: boolean
  onRequest: () => void
}

/** 끊긴 기기 한 대의 진행 단계와 보호자에게 부탁할 것. */
function OfflineDeviceCard({ row, requested, onRequest }: OfflineDeviceCardProps) {
  const { device, household } = row
  const guardian = household.guardians[0]?.name ?? '보호자'

  // 단계 시각은 마지막 수신 시각에 PRD의 끊김 단계(10분·1시간·6시간)를 더해 구한다.
  const steps = [
    { key: 'mark', after: OFFLINE_STEP_MINUTES.mark, text: '끊김 표시' },
    { key: 'guardian', after: OFFLINE_STEP_MINUTES.guardian, text: `${guardian}에게 알림` },
    { key: 'agency', after: OFFLINE_STEP_MINUTES.agency, text: '기관 목록에 올림' },
  ].map((step) => {
    const at = addMinutes(household.last_seen_at, step.after)
    return { ...step, at, done: at.getTime() <= now.getTime() }
  })

  const level = tempLevel(household.env.temp_c)

  return (
    <Card className="devices-offline-card">
      <div className="devices-offline-head">
        <h2 className="devices-offline-title">
          {household.alias} · {device.device_id}
        </h2>
        <DeviceStatusChip status={household.status} />
      </div>

      <ol className="devices-steps" aria-label="연결 끊김 뒤 진행 단계">
        {steps.map((step) => (
          <li
            key={step.key}
            className={step.done ? 'devices-step' : 'devices-step devices-step--pending'}
          >
            <span className="devices-step-mark">
              <Icon name={step.done ? 'check' : 'hourglass'} size={11} />
            </span>
            <strong className="devices-step-after">{formatDuration(step.after)}</strong>
            <span className="devices-step-text">
              {step.text}
              <span className="visually-hidden">{step.done ? ' (완료)' : ' (아직)'}</span>
            </span>
            <span className="devices-step-time">
              {formatHourMinute(step.at)}
              {step.done ? '' : ' 예정'}
            </span>
          </li>
        ))}
      </ol>

      <hr className="devices-divider" />

      <h3 className="devices-check-title">보호자에게 확인 부탁할 것</h3>
      <ul className="devices-checklist">
        {GUARDIAN_CHECKLIST.map((item) => (
          <li key={item}>
            <Icon name="dot" size={6} className="devices-bullet" />
            {item}
          </li>
        ))}
      </ul>

      <p className="devices-env">
        <Icon name="thermometer" size={14} className="devices-env-icon" />
        <span className="devices-env-text">
          끊기기 전 실내 {formatTemp(household.env.temp_c)} · 습도{' '}
          {formatHumidity(household.env.humidity)}
        </span>
        {level === 'ok' ? null : (
          <span className="devices-env-badge">{level === 'low' ? '온도 낮음' : '온도 높음'}</span>
        )}
      </p>

      {/* 서버 연결 전이라 화면에서만 "요청함"으로 바뀐다. */}
      <button
        type="button"
        className="devices-request-button"
        disabled={requested}
        onClick={onRequest}
      >
        <Icon name={requested ? 'check' : 'send'} size={16} />
        {requested ? `${guardian}에게 확인 요청함` : `${guardian}에게 확인 요청`}
      </button>
      <p className="visually-hidden" role="status">
        {requested ? `${guardian}에게 확인 요청을 보냈습니다.` : ''}
      </p>
    </Card>
  )
}

/** D7 기기 관리. 기기별 연결 상태, 와이파이 신호, 펌웨어·설정 반영을 본다. */
function DevicesPage() {
  const [refreshing, setRefreshing] = useState(false)
  const [requestedIds, setRequestedIds] = useState<string[]>([])

  // 가짜 데이터는 시각이 멈춰 있어 다시 읽어도 값이 같다. 누른 것만 잠깐 보여 준다.
  useEffect(() => {
    if (!refreshing) return
    const timer = window.setTimeout(() => setRefreshing(false), 600)
    return () => window.clearTimeout(timer)
  }, [refreshing])

  const total = deviceRows.length
  const offlineRows = deviceRows.filter((row) => row.household.status === 'offline')
  const firstOffline = offlineRows[0]
  const outdatedRows = deviceRows.filter((row) => row.device.firmware !== LATEST_FIRMWARE)
  const latestCount = total - outdatedRows.length
  const outdatedNames = outdatedRows.map((row) => row.household.alias).join(', ')

  const rollouts = [
    { key: 'firmware', label: `펌웨어 ${LATEST_FIRMWARE}`, applied: latestCount },
    {
      key: 'voice',
      label: '가족 음성',
      applied: deviceRows.filter((row) => row.device.family_voice_applied).length,
    },
    {
      key: 'rules',
      label: `판정 기준 (${NO_MOTION_HOURS}시간)`,
      applied: deviceRows.filter((row) => row.device.rules_applied).length,
    },
  ]

  // 띠의 왼쪽 끝은 24시간 전 같은 시(예: 지금 10시대면 어제 10시).
  const nowHour = Number(formatHourMinute(now).slice(0, 2))

  return (
    <>
      <PageHeader crumbs={[{ label: '기기 관리' }, { label: `${total}대` }]}>
        <div className="devices-refresh-note">
          <RefreshNote />
        </div>
        <button
          type="button"
          className="devices-refresh-button"
          aria-busy={refreshing}
          onClick={() => setRefreshing(true)}
        >
          <Icon
            name="refresh-cw"
            size={14}
            className={refreshing ? 'devices-refresh-icon--spin' : undefined}
          />
          새로 고침
        </button>
      </PageHeader>

      <main className="page-content">
        <EmergencyNotice />

        <SummaryRow>
          <SummaryCard
            bold
            label="등록 기기"
            icon="box"
            value={`${total}대`}
            note={`${pilot.startedMonth} 시범 운영 · ${pilot.area}`}
          />
          <SummaryCard
            bold
            label="연결됨"
            icon="wifi"
            value={`${total - offlineRows.length}대`}
            note={`${OFFLINE_STEP_MINUTES.mark}분 안에 소식 받음`}
            tone="ok"
          />
          <SummaryCard
            bold
            label="연결 끊김"
            icon="wifi-off"
            value={`${offlineRows.length}대`}
            note={
              firstOffline
                ? `${firstOffline.household.alias} · ${formatHourMinute(
                    firstOffline.household.last_seen_at,
                  )}부터 ${formatDuration(minutesBetween(firstOffline.household.last_seen_at, now))}`
                : '끊긴 기기가 없습니다'
            }
            tone="off"
          />
          <SummaryCard
            bold
            label={`펌웨어 ${LATEST_FIRMWARE}`}
            icon="refresh-cw"
            value={`${latestCount} / ${total}`}
            note={
              outdatedRows.length > 0
                ? `${outdatedNames}${topicParticle(outdatedNames)} 다음 연결 때 받아요`
                : '모든 기기가 받았어요'
            }
          />
        </SummaryRow>

        <div className="devices-main-row">
          <Card className="devices-link-card">
            <CardHeader
              title="연결 상태 · 최근 24시간"
              description={`1시간 칸 · 왼쪽 끝 = 어제 ${nowHour}시, 오른쪽 끝 = 지금`}
            >
              <div className="devices-legend">
                {LINK_LEGEND.map((item) => (
                  <LegendItem key={item.state} color={item.color} label={item.label} />
                ))}
              </div>
            </CardHeader>

            <div className="data-table device-table" role="table" aria-label="기기별 연결 상태">
              <div className="data-table-head" role="row">
                <span role="columnheader">기기</span>
                <span role="columnheader">가구</span>
                <span role="columnheader">가구 상태</span>
                <span role="columnheader">최근 24시간 연결</span>
                <span role="columnheader">와이파이 신호</span>
                <span role="columnheader">펌웨어</span>
                <span role="columnheader">마지막 수신</span>
              </div>
              {deviceRows.map(({ device, household }) => {
                const offline = household.status === 'offline'
                const level = wifiSignalLevel(device.rssi_dbm)
                return (
                  <div
                    key={device.device_id}
                    className={offline ? 'data-table-row device-row--offline' : 'data-table-row'}
                    role="row"
                  >
                    <span role="cell" className="device-id">
                      {device.device_id}
                    </span>
                    <span role="cell">
                      <Link
                        to={`/households/${household.id}`}
                        className="data-table-row-link device-alias"
                      >
                        {household.alias}
                      </Link>
                    </span>
                    <span role="cell" className="device-cell">
                      <DeviceStatusChip status={household.status} />
                    </span>
                    <span role="cell" className="device-cell">
                      <UptimeStrip
                        states={device.hourly_link}
                        summary={linkSummary(device.hourly_link)}
                      />
                    </span>
                    <span role="cell" className="device-cell device-signal">
                      <SignalBars level={level} summary={`와이파이 신호 4칸 중 ${level}칸`} />
                      <span className="device-signal-value">{device.rssi_dbm} dBm</span>
                    </span>
                    <span role="cell" className="device-cell device-firmware">
                      {device.firmware}
                      {device.firmware === LATEST_FIRMWARE ? null : (
                        <span className="device-pending">대기</span>
                      )}
                    </span>
                    <span role="cell" className={offline ? 'device-last-seen--stale' : undefined}>
                      {formatTime(household.last_seen_at)}
                    </span>
                  </div>
                )
              })}
            </div>

            <p className="devices-signal-note">
              <Icon name="info" size={14} />
              신호 세기는 기기가 보내는 값의 예시이며, 실측 뒤 기준을 정합니다.
            </p>
          </Card>

          <div className="devices-side">
            {offlineRows.map((row) => (
              <OfflineDeviceCard
                key={row.device.device_id}
                row={row}
                requested={requestedIds.includes(row.device.device_id)}
                onRequest={() => setRequestedIds((ids) => [...ids, row.device.device_id])}
              />
            ))}

            <Card className="devices-rollout-card" gap={10}>
              <CardHeader
                title="설정 · 펌웨어 반영"
                description="기기는 1시간마다 서버에서 받아 가요"
              />
              {rollouts.map((item) => (
                <div key={item.key} className="devices-rollout">
                  <div className="devices-rollout-head">
                    <span>{item.label}</span>
                    <strong>
                      {item.applied} / {total}대
                    </strong>
                  </div>
                  <div
                    className="devices-progress"
                    role="progressbar"
                    aria-label={`${item.label} 반영`}
                    aria-valuemin={0}
                    aria-valuemax={total}
                    aria-valuenow={item.applied}
                  >
                    <span style={{ width: `${total > 0 ? (item.applied / total) * 100 : 0}%` }} />
                  </div>
                </div>
              ))}
              <p className="devices-rollout-note">
                서버에서 기기로 바로 보내는 명령은 없어요. 끊긴 기기는 다시 연결될 때 받아요.
              </p>
            </Card>
          </div>
        </div>
      </main>
    </>
  )
}

export default DevicesPage

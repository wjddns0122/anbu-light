import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { Card, CardHeader } from '../components/Card.tsx'
import EmergencyNotice from '../components/EmergencyNotice.tsx'
import Icon from '../components/Icon.tsx'
import LoadGate from '../components/LoadGate.tsx'
import NoteTags from '../components/NoteTags.tsx'
import { SummaryCard, SummaryRow } from '../components/SummaryCard.tsx'
import UptimeStrip, { UptimeCell, type LinkCell } from '../components/charts/UptimeStrip.tsx'
import { ALERT_STAGE_LABEL } from '../data/alert-labels.ts'
import { OFFLINE_STEP_MINUTES, PILOT, formatDuration, minutesBetween } from '../data/device-rules.ts'
import {
  LINK_HOURS,
  LINK_STATE_LABEL,
  clockText,
  deviceNotes,
  deviceViews,
  firmwareCounts,
  linkSummary,
  offlineSteps,
  oldestComputedAt,
  type DeviceView,
} from '../data/device-view.ts'
import {
  NO_VALUE,
  formatAlertNo,
  formatHumidity,
  formatRecent,
  formatTemp,
  kstHour,
} from '../data/format.ts'
import { isServerDelayed } from '../data/household-view.ts'
import { useNow } from '../data/now.ts'
import {
  useAlerts,
  useDeviceAssignments,
  useDeviceStatuses,
  useDevices,
  useHouseholdStatuses,
  useOfflineSpans,
} from '../data/queries.ts'
import { STATUS_ICON, STATUS_LABEL } from '../data/status.ts'
import { tempLevel } from '../data/thresholds.ts'
import type { HouseholdStatus } from '../data/types.ts'
import { PageHeader, RefreshNote } from '../layouts/PageHeader.tsx'
import '../components/DataTable.css'
import './DevicesPage.css'

/** 연결 띠 범례. 띠와 같은 칸 모양을 쓴다. */
const LINK_LEGEND: { label: string; cell: LinkCell }[] = [
  { label: LINK_STATE_LABEL.up, cell: { state: 'up', test: false } },
  { label: LINK_STATE_LABEL.partial, cell: { state: 'partial', test: false } },
  { label: LINK_STATE_LABEL.down, cell: { state: 'down', test: false } },
  { label: LINK_STATE_LABEL.none, cell: { state: 'none', test: false } },
  { label: '시험 (빗금)', cell: { state: 'down', test: true } },
]

const GUARDIAN_CHECKLIST = [
  '플러그가 꽂혀 있는지',
  '공유기가 켜져 있는지',
  '정전·이사·장기 외출은 아닌지',
]

/** "새로 고침"을 누른 것이 보이도록 아이콘을 돌리는 가장 짧은 시간. */
const REFRESH_SPIN_MS = 600

/** 표와 카드에 넣는 작은 상태 배지. 색 + 아이콘 + 글자를 함께 쓴다. */
function DeviceStatusChip({ status }: { status: HouseholdStatus }) {
  return (
    <span className={`device-chip device-chip--${status}`}>
      <Icon name={STATUS_ICON[status]} size={12} />
      {STATUS_LABEL[status]}
    </span>
  )
}

/** 카드 제목: 가구 별칭 · 기기 번호 + 가구 상태. */
function DeviceCardHead({ view }: { view: DeviceView }) {
  return (
    <div className="devices-offline-head">
      <h2 className="devices-offline-title">
        {view.household ? `${view.household.alias} · ` : ''}
        {view.device.device_id}
      </h2>
      {view.household ? <DeviceStatusChip status={view.household.status} /> : null}
    </div>
  )
}

/** 가구 상세로 가는 단추 모양 링크. 알림 확인·종료는 가구 상세에서 한다. */
function DetailLink({ view, children }: { view: DeviceView; children: string }) {
  if (view.device.household_id === null) return null
  return (
    <Link to={`/households/${view.device.household_id}`} className="devices-detail-link">
      {children}
      <Icon name="chevron-right" size={16} />
    </Link>
  )
}

type DeviceCardProps = {
  view: DeviceView
  now: Date
}

/** 끊긴 기기 한 대의 진행 단계와 보호자에게 부탁할 것. */
function OfflineDeviceCard({ view, now }: DeviceCardProps) {
  const { status } = view
  const steps = offlineSteps(view, now)
  const level = tempLevel(status?.temp_c)

  return (
    <Card className="devices-offline-card">
      <DeviceCardHead view={view} />
      <NoteTags notes={deviceNotes(view)} />

      {steps ? (
        <ol className="devices-steps" aria-label="연결 끊김 뒤 진행 단계">
          {steps.map((step) => (
            <li
              key={step.key}
              className={step.done ? 'devices-step' : 'devices-step devices-step--pending'}
            >
              <span className="devices-step-mark">
                <Icon name={step.done ? 'check' : 'hourglass'} size={11} />
              </span>
              <strong className="devices-step-after">{formatDuration(step.afterMinutes)}</strong>
              <span className="devices-step-text">
                {step.text}
                <span className="visually-hidden">{step.done ? ' (완료)' : ' (아직)'}</span>
              </span>
              <span className="devices-step-time">
                {clockText(step.at, now)}
                {step.done ? '' : step.at.getTime() > now.getTime() ? ' 예정' : ' 지남'}
              </span>
            </li>
          ))}
        </ol>
      ) : (
        <p className="devices-card-text">
          이 기기는 아직 한 번도 소식을 보내지 않았어요. 전원과 와이파이 설정을 확인해 주세요.
        </p>
      )}
      {steps && status?.test_mode ? (
        <p className="devices-card-note">시험 모드 기기라 단계 시각이 다를 수 있어요.</p>
      ) : null}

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

      {status && status.temp_c !== null ? (
        <p className="devices-env">
          <Icon name="thermometer" size={14} className="devices-env-icon" />
          <span className="devices-env-text">
            끊기기 전 실내 {formatTemp(status.temp_c)} · 습도 {formatHumidity(status.humidity)}
            {status.env_simulated ? ' (시험)' : ''}
          </span>
          {level === 'ok' ? null : (
            <span className="devices-env-badge">{level === 'low' ? '온도 낮음' : '온도 높음'}</span>
          )}
        </p>
      ) : null}

      <DetailLink view={view}>가구 상세 보기</DetailLink>
    </Card>
  )
}

/** 다시 연결됐지만 끊김 알림이 아직 열려 있는 기기. 사람이 가구 상세에서 종료해야 닫힌다 (I3 5절). */
function OpenAlertDeviceCard({ view, now }: DeviceCardProps) {
  const alert = view.openOfflineAlert
  if (!alert) return null
  const reconnected = alert.alert_actions.find((action) => action.type === 'reconnected')

  return (
    <Card className="devices-offline-card">
      <DeviceCardHead view={view} />
      <NoteTags notes={deviceNotes(view)} />
      <p className="devices-card-text">
        {reconnected
          ? `${clockText(reconnected.created_at, now)}에 다시 연결됐어요.`
          : '기기는 지금 연결돼 있어요.'}{' '}
        끊김 알림 {formatAlertNo(alert.alert_no)}({ALERT_STAGE_LABEL[alert.stage]}
        {alert.test_mode ? ', 시험' : ''})이 아직 열려 있어요. 확인한 뒤 가구 상세에서 종료해
        주세요.
      </p>
      <DetailLink view={view}>가구 상세에서 종료하기</DetailLink>
    </Card>
  )
}

/** D7 기기 관리. 기기별 연결 상태와 펌웨어 버전을 본다. */
function DevicesPage() {
  const now = useNow()
  const [refreshing, setRefreshing] = useState(false)

  const devicesQuery = useDevices()
  const statusQuery = useDeviceStatuses()
  const householdsQuery = useHouseholdStatuses()
  // 가구 목록(D2)과 같은 7일치를 읽어 두고, 띠는 그 가운데 최근 24시간만 쓴다.
  const spansQuery = useOfflineSpans(7)
  const assignmentsQuery = useDeviceAssignments()
  const alertsQuery = useAlerts()
  const queries = [
    devicesQuery,
    statusQuery,
    householdsQuery,
    spansQuery,
    assignmentsQuery,
    alertsQuery,
  ]

  const loaded = queries.every((query) => query.data !== undefined)
  const statuses = statusQuery.data
  const households = householdsQuery.data

  const views = useMemo(
    () =>
      deviceViews({
        devices: devicesQuery.data ?? [],
        statuses: statuses ?? [],
        households: households ?? [],
        spans: spansQuery.data ?? [],
        assignments: assignmentsQuery.data ?? [],
        alerts: alertsQuery.data ?? [],
        now,
      }),
    [
      devicesQuery.data,
      statuses,
      households,
      spansQuery.data,
      assignmentsQuery.data,
      alertsQuery.data,
      now,
    ],
  )

  const total = views.length
  const offlineViews = views.filter((view) => view.offline)
  const firstOffline = offlineViews[0]
  // 다시 연결됐는데 끊김 알림이 열려 있는 기기.
  const openAlertViews = views.filter((view) => !view.offline && view.openOfflineAlert !== null)
  // 기기가 없는 가구는 기기 목록에 넣지 않고 수만 알린다 (I3 10절 11번).
  const withoutDevice = (households ?? []).filter((household) => household.device_id === null)

  const firmware = firmwareCounts(views)
  const knownFirmware = firmware.filter((item) => item.version !== null)
  const firmwareList = firmware
    .map((item) => `${item.version ?? '모름'} ${item.count}대`)
    .join(' · ')
  const sameFirmware = knownFirmware.length === 1 && firmware.length === 1

  const computedAt = oldestComputedAt(statuses ?? [])

  // 띠의 왼쪽 끝은 23시간 전의 시(예: 지금 10시대면 어제 11시), 오른쪽 끝은 지금 시간.
  const firstHour = (kstHour(now) + 1) % 24

  async function refresh() {
    setRefreshing(true)
    try {
      await Promise.all([
        ...queries.map((query) => query.refetch()),
        new Promise((resolve) => setTimeout(resolve, REFRESH_SPIN_MS)),
      ])
    } finally {
      setRefreshing(false)
    }
  }

  function firstOfflineNote(view: DeviceView): string {
    const alias = view.household?.alias ?? view.device.device_id
    const lastSeenAt = view.status?.last_seen_at ?? null
    if (lastSeenAt === null) return `${alias} · 아직 수신 없음`
    return `${alias} · ${clockText(lastSeenAt, now)}부터 ${formatDuration(minutesBetween(lastSeenAt, now))}`
  }

  return (
    <>
      <PageHeader
        crumbs={loaded ? [{ label: '기기 관리' }, { label: `${total}대` }] : [{ label: '기기 관리' }]}
      >
        <div className="devices-refresh-note">
          <RefreshNote
            at={computedAt}
            delayed={isServerDelayed(computedAt, now)}
            failed={statusQuery.isError && statusQuery.data !== undefined}
          />
        </div>
        <button
          type="button"
          className="devices-refresh-button"
          aria-busy={refreshing}
          disabled={refreshing}
          onClick={() => void refresh()}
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

        <LoadGate queries={queries}>
          <SummaryRow>
            <SummaryCard
              bold
              label="등록 기기"
              icon="box"
              value={`${total}대`}
              note={`${PILOT.startedMonth} 시범 운영 · ${PILOT.area}`}
            />
            <SummaryCard
              bold
              label="연결됨"
              icon="wifi"
              value={`${total - offlineViews.length}대`}
              note={`${OFFLINE_STEP_MINUTES.mark}분 안에 소식 받음`}
              tone="ok"
            />
            <SummaryCard
              bold
              label="연결 끊김"
              icon="wifi-off"
              value={`${offlineViews.length}대`}
              note={firstOffline ? firstOfflineNote(firstOffline) : '끊긴 기기가 없습니다'}
              tone="off"
            />
            <SummaryCard
              bold
              label="펌웨어 버전"
              icon="refresh-cw"
              value={
                knownFirmware.length === 0
                  ? NO_VALUE
                  : sameFirmware
                    ? (knownFirmware[0].version ?? NO_VALUE)
                    : `${knownFirmware.length}가지`
              }
              note={
                knownFirmware.length === 0
                  ? '버전을 알린 기기가 없어요'
                  : sameFirmware
                    ? '모든 기기가 같은 버전이에요'
                    : firmwareList
              }
            />
          </SummaryRow>

          <div className="devices-main-row">
            <Card className="devices-link-card">
              <CardHeader
                title={`연결 상태 · 최근 ${LINK_HOURS}시간`}
                description={`1시간 칸 · 왼쪽 끝 = ${firstHour === 0 ? '오늘' : '어제'} ${firstHour}시, 오른쪽 끝 = 지금`}
              >
                <div className="devices-legend">
                  {LINK_LEGEND.map((item) => (
                    <span key={item.label} className="devices-legend-item">
                      <UptimeCell cell={item.cell} className="devices-legend-swatch" />
                      {item.label}
                    </span>
                  ))}
                </div>
              </CardHeader>

              {total === 0 ? (
                <p className="devices-empty">
                  등록된 기기가 아직 없어요. 보호자가 앱에서 기기를 등록하면 여기에 보여요.
                </p>
              ) : (
                <div className="data-table device-table" role="table" aria-label="기기별 연결 상태">
                  <div className="data-table-head" role="row">
                    <span role="columnheader">기기</span>
                    <span role="columnheader">가구</span>
                    <span role="columnheader">가구 상태</span>
                    <span role="columnheader">최근 {LINK_HOURS}시간 연결</span>
                    <span role="columnheader">펌웨어</span>
                    <span role="columnheader">마지막 수신</span>
                    <span role="columnheader">참고</span>
                  </div>
                  {views.map((view) => {
                    const { device, status, household, offline } = view
                    const lastSeenAt = status?.last_seen_at ?? null
                    return (
                      <div
                        key={device.device_id}
                        className={
                          offline ? 'data-table-row device-row--offline' : 'data-table-row'
                        }
                        role="row"
                      >
                        <span role="cell" className="device-id">
                          {device.device_id}
                        </span>
                        <span role="cell">
                          {household ? (
                            <Link
                              to={`/households/${household.household_id}`}
                              className="data-table-row-link device-alias"
                            >
                              {household.alias}
                            </Link>
                          ) : (
                            NO_VALUE
                          )}
                        </span>
                        <span role="cell" className="device-cell">
                          {household ? <DeviceStatusChip status={household.status} /> : NO_VALUE}
                        </span>
                        <span role="cell" className="device-cell">
                          <UptimeStrip
                            cells={view.cells}
                            summary={linkSummary(view.cells, lastSeenAt !== null)}
                          />
                        </span>
                        <span role="cell">{status?.fw ?? NO_VALUE}</span>
                        <span role="cell" className={offline ? 'device-last-seen--stale' : undefined}>
                          {lastSeenAt === null ? '아직 수신 없음' : formatRecent(lastSeenAt, now)}
                        </span>
                        <span role="cell" className="device-cell">
                          <NoteTags notes={deviceNotes(view)} />
                        </span>
                      </div>
                    )
                  })}
                </div>
              )}

              <p className="devices-table-note">
                <Icon name="info" size={14} />
                연결 띠는 서버가 소식을 받은 시각으로 남긴 끊김 기록이에요. 10분보다 짧은 끊김은
                나오지 않아요.
              </p>
              {withoutDevice.length > 0 ? (
                <p className="devices-table-note">
                  <Icon name="box" size={14} />
                  기기 없는 가구 {withoutDevice.length}곳 (
                  {withoutDevice.map((household) => household.alias).join(', ')})은 이 목록에
                  없어요.
                </p>
              ) : null}
            </Card>

            <div className="devices-side">
              {offlineViews.map((view) => (
                <OfflineDeviceCard key={view.device.device_id} view={view} now={now} />
              ))}
              {openAlertViews.map((view) => (
                <OpenAlertDeviceCard key={view.device.device_id} view={view} now={now} />
              ))}

              <Card className="devices-version-card" gap={10}>
                <CardHeader title="펌웨어 버전" description="기기가 마지막으로 알린 버전이에요" />
                {firmware.length === 0 ? (
                  <p className="devices-version-note">등록된 기기가 없어요.</p>
                ) : null}
                {firmware.map((item) => {
                  const label = item.version ?? '알린 적 없음'
                  return (
                    <div key={label} className="devices-version">
                      <div className="devices-version-head">
                        <span>{label}</span>
                        <strong>
                          {item.count} / {total}대
                        </strong>
                      </div>
                      <div
                        className="devices-progress"
                        role="progressbar"
                        aria-label={`펌웨어 ${label} 기기 수`}
                        aria-valuemin={0}
                        aria-valuemax={total}
                        aria-valuenow={item.count}
                      >
                        <span style={{ width: `${(item.count / total) * 100}%` }} />
                      </div>
                    </div>
                  )
                })}
                <p className="devices-version-note">
                  어느 버전이 최신인지, 가족 음성과 판정 기준이 기기에 반영됐는지는 서버가 아직
                  알려 주지 않아요.
                </p>
              </Card>
            </div>
          </div>
        </LoadGate>
      </main>
    </>
  )
}

export default DevicesPage

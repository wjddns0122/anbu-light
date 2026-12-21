// 기기 관리 화면(D7)이 서버 자료를 묶어 보일 때의 규칙 (I3 4절 기기 상태·끊김 기록, 7절 "D7 연결 띠").
// 서버가 주지 않는 값(Wi-Fi 신호 세기, 최신 펌웨어 여부, 판정값·가족 음성 반영)은 다루지 않는다.
import type { LinkCell, LinkState } from '../components/charts/UptimeStrip.tsx'
import { hasAction } from './alert-view.ts'
import type {
  AlertWithActions,
  DeviceAssignmentRow,
  DeviceOfflineSpanRow,
  DeviceRow,
  DeviceStatusRow,
  HouseholdStatusRow,
} from './db.ts'
import { OFFLINE_STEP_MINUTES, addMinutes } from './device-rules.ts'
import { formatDateTime, formatHourMinute, kstDayNumber, startOfKstHour } from './format.ts'
import type { Note } from './household-view.ts'
import { OFFLINE_AFTER_MINUTES } from './thresholds.ts'

const MINUTE_MS = 60 * 1000
const HOUR_MS = 60 * MINUTE_MS

/** 연결 띠가 보여 주는 시간 수. 마지막 칸이 지금 시간이다. */
export const LINK_HOURS = 24

const time = (value: string) => new Date(value).getTime()

/** 오늘이면 "05:40", 다른 날이면 "12.29 21:14" (시각만 쓰면 오늘로 읽히기 때문). */
export function clockText(value: string | Date, now: Date): string {
  return kstDayNumber(value) === kstDayNumber(now) ? formatHourMinute(value) : formatDateTime(value)
}

/** 기기 한 대와 그 기기에 딸린 자료. */
export type DeviceView = {
  device: DeviceRow
  /** 서버가 계산한 기기 상태. 아직 계산 전이면 null. */
  status: DeviceStatusRow | null
  /** 기기가 놓인 가구의 지금 상태. */
  household: HouseholdStatusRow | null
  /** 끊겨 있는지: 마지막 수신 뒤 10분이 지났거나, 아직 한 번도 보내지 않았다 (PRD D5, I3 10절 11번). */
  offline: boolean
  /** 이 기기의 열린 끊김 알림 (가장 최근 것). */
  openOfflineAlert: AlertWithActions | null
  /** 지금 끊김(마지막 수신 뒤)에 생긴 끊김 알림. 사람이 이미 닫았어도 넣는다. */
  episodeAlert: AlertWithActions | null
  /** 최근 24시간의 시간별 연결 상태 (오래된 시간부터). */
  cells: LinkCell[]
}

type Span = { from: number; to: number }

/** 구간들이 [start, end)를 덮는 길이(ms). 겹치는 구간은 한 번만 센다. */
function coveredMs(spans: Span[], start: number, end: number): number {
  let covered = 0
  let cursor = start
  for (const span of spans.slice().sort((a, b) => a.from - b.from)) {
    const from = Math.max(span.from, cursor)
    const to = Math.min(span.to, end)
    if (to > from) {
      covered += to - from
      cursor = to
    }
  }
  return covered
}

/**
 * 최근 24시간의 연결 띠 (I3 7절).
 * 끊김 기록이 그 시간 전체를 덮으면 끊김, 일부만 덮으면 일부 끊김이고, 배정 구간 밖은 "설치 전 / 기기 없음"이다.
 * 지금 시간 칸은 지금까지만 본다. 한 번도 보내지 않은 기기는 끊김 기록이 없으므로 모든 칸을 비운다.
 * `spans`는 그 기기의 끊김 기록, `assignments`는 그 가구의 배정 구간만 준다.
 */
export function linkCells(
  spans: DeviceOfflineSpanRow[],
  assignments: DeviceAssignmentRow[],
  everSeen: boolean,
  now: Date,
): LinkCell[] {
  const nowTime = now.getTime()
  const currentHour = startOfKstHour(now).getTime()
  const assigned: Span[] = assignments
    .map((item) => ({
      from: time(item.valid_from),
      to: item.valid_to === null ? Infinity : time(item.valid_to),
    }))
    .filter((span) => span.to > span.from)
  const offline = spans
    .map((span) => ({
      from: time(span.started_at),
      to: span.ended_at === null ? nowTime : time(span.ended_at),
      test: span.test_mode,
    }))
    .filter((span) => span.to > span.from)

  return Array.from({ length: LINK_HOURS }, (_, index): LinkCell => {
    const start = currentHour - (LINK_HOURS - 1 - index) * HOUR_MS
    const end = Math.min(start + HOUR_MS, nowTime)
    const inAssignment = assigned.some((span) => span.from < end && span.to > start)
    if (!inAssignment || !everSeen) return { state: 'none', test: false }

    const overlapping = offline.filter((span) => span.from < end && span.to > start)
    const covered = coveredMs(overlapping, start, end)
    const state: LinkState = covered <= 0 ? 'up' : covered >= end - start ? 'down' : 'partial'
    return { state, test: overlapping.some((span) => span.test) }
  })
}

/** 연결 띠의 상태 이름 (범례·설명에 쓴다). */
export const LINK_STATE_LABEL: Record<LinkState, string> = {
  up: '연결',
  partial: '일부 끊김',
  down: '끊김',
  none: '설치 전 / 기기 없음',
}

/** "최근 24시간 중 연결 20시간, 일부 끊김 0시간, 끊김 4시간" (색만으로 전하지 않도록 글로 적는다). */
export function linkSummary(cells: LinkCell[], everSeen: boolean): string {
  if (!everSeen) return '아직 수신 없음 (연결 기록이 없어요)'
  const count = (state: LinkState) => cells.filter((cell) => cell.state === state).length
  const parts = (['up', 'partial', 'down'] as const).map(
    (state) => `${LINK_STATE_LABEL[state]} ${count(state)}시간`,
  )
  if (count('none') > 0) parts.push(`${LINK_STATE_LABEL.none} ${count('none')}시간`)
  const test = cells.filter((cell) => cell.test).length
  return `최근 ${cells.length}시간 중 ${parts.join(', ')}${test > 0 ? ` (시험 모드 끊김 ${test}시간)` : ''}`
}

type DeviceViewInput = {
  devices: DeviceRow[]
  statuses: DeviceStatusRow[]
  households: HouseholdStatusRow[]
  spans: DeviceOfflineSpanRow[]
  assignments: DeviceAssignmentRow[]
  /** 최신 순 알림 (시험 알림 포함). */
  alerts: AlertWithActions[]
  now: Date
}

/** 기기 목록을 화면용으로 묶는다. 기기 번호 순. */
export function deviceViews(input: DeviceViewInput): DeviceView[] {
  const { devices, statuses, households, spans, assignments, alerts, now } = input

  return devices
    .slice()
    .sort((a, b) => a.device_id.localeCompare(b.device_id))
    .map((device): DeviceView => {
      // 기기 상태는 그 기기가 지금 놓인 가구의 행만 쓴다 (I3 3절).
      const status =
        statuses.find(
          (row) => row.device_id === device.device_id && row.household_id === device.household_id,
        ) ?? null
      const lastSeenAt = status?.last_seen_at ?? null
      const offline =
        lastSeenAt === null || time(lastSeenAt) < now.getTime() - OFFLINE_AFTER_MINUTES * MINUTE_MS

      const offlineAlerts = alerts.filter(
        (alert) =>
          alert.kind === 'offline' &&
          alert.device_id === device.device_id &&
          alert.household_id === device.household_id,
      )

      return {
        device,
        status,
        household:
          households.find((household) => household.household_id === device.household_id) ?? null,
        offline,
        openOfflineAlert: offlineAlerts.find((alert) => alert.state !== 'closed') ?? null,
        episodeAlert:
          offline && lastSeenAt !== null
            ? (offlineAlerts.find((alert) => time(alert.created_at) >= time(lastSeenAt)) ?? null)
            : null,
        cells: linkCells(
          spans.filter(
            (span) =>
              span.device_id === device.device_id && span.household_id === device.household_id,
          ),
          assignments.filter((item) => item.household_id === device.household_id),
          lastSeenAt !== null,
          now,
        ),
      }
    })
}

/** 기기 옆에 함께 보일 표시들 (I3 4절: 시험, 센서 점검 필요, 집계 전, 확인 중 끊김, 다시 연결됨). */
export function deviceNotes(view: DeviceView): Note[] {
  const { status, offline, openOfflineAlert } = view
  const notes: Note[] = []
  if (status === null) notes.push({ label: '상태 계산 전', tone: 'neutral' })
  if (status?.test_mode) notes.push({ label: '시험', tone: 'neutral' })
  if (offline && (status?.check_started_at ?? openOfflineAlert?.check_started_at ?? null) !== null) {
    notes.push({ label: '확인 중 끊김', tone: 'warn' })
  }
  if (!offline && openOfflineAlert) {
    notes.push({
      label: hasAction(openOfflineAlert, 'reconnected') ? '다시 연결됨' : '끊김 알림 열림',
      tone: 'warn',
    })
  }
  if (status?.sensor_error_at) notes.push({ label: '센서 점검 필요', tone: 'warn' })
  if (status !== null && status.activity_at === null) notes.push({ label: '집계 전', tone: 'neutral' })
  return notes
}

export type OfflineStep = {
  key: 'mark' | 'guardian' | 'agency'
  /** 마지막 수신 뒤 몇 분에 일어나는 단계인지. */
  afterMinutes: number
  text: string
  /** 일어난 시각. 아직이면 일어날 시각. */
  at: Date
  done: boolean
}

/**
 * 끊긴 기기의 진행 단계 (PRD S5·D5: 10분 표시 → 1시간 보호자 알림 → 6시간 기관 목록).
 * 보호자 알림과 기관 단계는 서버가 만든 끊김 알림으로 확인하고, 아직이면 마지막 수신 시각으로 예정 시각을 구한다.
 * 한 번도 보내지 않은 기기는 기준 시각이 없어 null이다.
 */
export function offlineSteps(view: DeviceView, now: Date): OfflineStep[] | null {
  const lastSeenAt = view.status?.last_seen_at ?? null
  if (lastSeenAt === null) return null

  const alert = view.episodeAlert
  const markAt = addMinutes(lastSeenAt, OFFLINE_STEP_MINUTES.mark)
  const toAgency = alert?.alert_actions.find((action) => action.type === 'notified_agency')

  return [
    {
      key: 'mark',
      afterMinutes: OFFLINE_STEP_MINUTES.mark,
      text: '끊김 표시',
      at: markAt,
      done: markAt.getTime() <= now.getTime(),
    },
    {
      key: 'guardian',
      afterMinutes: OFFLINE_STEP_MINUTES.guardian,
      text: '보호자에게 알림',
      at: alert ? new Date(alert.created_at) : addMinutes(lastSeenAt, OFFLINE_STEP_MINUTES.guardian),
      done: alert !== null,
    },
    {
      key: 'agency',
      afterMinutes: OFFLINE_STEP_MINUTES.agency,
      text: '기관 목록에 올림',
      at: toAgency
        ? new Date(toAgency.created_at)
        : addMinutes(lastSeenAt, OFFLINE_STEP_MINUTES.agency),
      done: alert?.stage === 'agency',
    },
  ]
}

/**
 * 기기 상태를 서버가 마지막으로 계산한 시각 가운데 가장 오래된 것 ("hh:mm 기준"에 쓴다).
 * 행마다 `updated_at`과 `activity_at` 중 이른 시각을 쓴다 (I3 3절 `status_at`과 같은 정의). 행이 없으면 null.
 */
export function oldestComputedAt(statuses: DeviceStatusRow[]): string | null {
  return statuses.reduce<string | null>((oldest, row) => {
    const at =
      row.activity_at !== null && time(row.activity_at) < time(row.updated_at)
        ? row.activity_at
        : row.updated_at
    return oldest === null || time(at) < time(oldest) ? at : oldest
  }, null)
}

export type FirmwareCount = {
  /** 기기가 마지막으로 알린 버전. 알린 적이 없으면 null. */
  version: string | null
  count: number
}

/** 펌웨어 버전별 기기 수 (많은 순, 모르는 것은 맨 뒤). 어느 버전이 최신인지는 서버가 주지 않는다. */
export function firmwareCounts(views: DeviceView[]): FirmwareCount[] {
  const counts = new Map<string | null, number>()
  for (const view of views) {
    const version = view.status?.fw ?? null
    counts.set(version, (counts.get(version) ?? 0) + 1)
  }
  return [...counts.entries()]
    .map(([version, count]) => ({ version, count }))
    .sort((a, b) => {
      if ((a.version === null) !== (b.version === null)) return a.version === null ? 1 : -1
      return b.count - a.count || (b.version ?? '').localeCompare(a.version ?? '')
    })
}

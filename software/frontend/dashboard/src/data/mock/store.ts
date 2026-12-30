// 서버 없이 화면을 볼 때 쓰는 지어낸 자료. 모양은 서버–앱 약속(I3)의 표·뷰와 같다.
// 이름·연락처·기기는 모두 지어낸 값이다 (어르신은 별칭만, 번호는 010-0000-000x 꼴).
// 시각은 이 파일을 읽은 순간을 기준으로 "몇 분 전"으로 만든다 (software/backend/supabase/seed.sql과 같은 방식).
import type {
  AlertActionType,
  AlertRow,
  DeviceAssignmentRow,
  DeviceOfflineSpanRow,
  DeviceRow,
  DeviceStatusRow,
  HourlyActivityRow,
  HouseholdSettingsRow,
  HouseholdStatusRow,
  MemberRow,
  VisitResultRow,
} from '../db.ts'
import { quickAwayUntil } from '../life-settings.ts'
import type { AlertKind, AlertStage, AlertState, CloseReason } from '../types.ts'

const MINUTE_MS = 60 * 1000
const HOUR_MS = 60 * MINUTE_MS
const DAY_MIN = 24 * 60

/** 자료의 기준 시각 (이 파일을 읽은 순간). */
const loadedAt = Date.now()

/** 기준 시각에서 `minutes`분 전. */
const ago = (minutes: number) => new Date(loadedAt - minutes * MINUTE_MS).toISOString()

// ---------------------------------------------------------------------------
// 사람
// ---------------------------------------------------------------------------

/** 가짜 데이터에서 로그인한 담당자. */
export const MOCK_STAFF_ID = '00000000-0000-4000-8000-0000000000c1'

export const members: MemberRow[] = [
  { id: MOCK_STAFF_ID, role: 'staff', display_name: '담당자1' },
  ...[1, 2, 3, 4, 5, 6, 7, 8].map(
    (n): MemberRow => ({ id: guardianId(n), role: 'guardian', display_name: `보호자${n}` }),
  ),
]

function guardianId(n: number): string {
  return `00000000-0000-4000-8000-0000000000a${n}`
}

/** 보호자 연락처 (`member_phones`). 지어낸 번호. */
export const memberPhones: { member_id: string; phone: string }[] = [1, 2, 3, 4, 5, 6, 7, 8].map(
  (n) => ({ member_id: guardianId(n), phone: `0100000000${n}` }),
)

// ---------------------------------------------------------------------------
// 가구와 기기
// ---------------------------------------------------------------------------

type Household = { id: string; alias: string; agency_name: string | null }

const AGENCY = '노원 시험 기관'

const householdId = (letter: string) => `00000000-0000-4000-8000-00000000000${letter}`

const H = {
  A: householdId('a'),
  B: householdId('b'),
  C: householdId('c'),
  D: householdId('d'),
  E: householdId('e'),
  F: householdId('f'),
  G: householdId('1'),
  H: householdId('2'),
} as const

export const households: Household[] = [
  { id: H.A, alias: '상계동 A', agency_name: AGENCY }, // 열린 비상 (기관 단계)
  { id: H.B, alias: '중계동 B', agency_name: AGENCY }, // 무응답 알림, 보호자가 확인함
  { id: H.C, alias: '월계동 C', agency_name: AGENCY }, // 확인 중에 끊김, 저온
  { id: H.D, alias: '공릉동 D', agency_name: AGENCY }, // 본인 확인 중
  { id: H.E, alias: '하계동 E', agency_name: AGENCY }, // 정상
  { id: H.F, alias: '창동 F', agency_name: AGENCY }, // 다시 연결됐지만 열린 기관 단계 끊김 알림, 센서 점검
  { id: H.G, alias: '도봉동 G', agency_name: AGENCY }, // 시험 모드 기기와 시험 알림
  { id: H.H, alias: '방학동 H', agency_name: AGENCY }, // 기기 없음
]

/** 가구에 연결된 사람 (`household_members`). 담당자는 모든 가구에 배정돼 있다. */
export const householdMembers: { member_id: string; household_id: string }[] = [
  ...households.map((household) => ({ member_id: MOCK_STAFF_ID, household_id: household.id })),
  ...households.map((household, index) => ({
    member_id: guardianId(index + 1),
    household_id: household.id,
  })),
]

export const devices: DeviceRow[] = [
  { device_id: 'anbu-001', household_id: H.A, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-002', household_id: H.B, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-003', household_id: H.C, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-004', household_id: H.D, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-005', household_id: H.E, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-006', household_id: H.F, created_at: ago(20 * DAY_MIN) },
  { device_id: 'anbu-007', household_id: H.G, created_at: ago(2 * DAY_MIN) },
]

/** 배정 구간. 도봉동 G는 16시간 전에 설치했다 ("설치 전" 시간 예시). */
export const deviceAssignments: DeviceAssignmentRow[] = [
  { household_id: H.A, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.B, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.C, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.D, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.E, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.F, valid_from: ago(14 * DAY_MIN), valid_to: null },
  { household_id: H.G, valid_from: ago(16 * 60 + 20), valid_to: null },
]

type DeviceStatusSeed = Partial<DeviceStatusRow> & { device_id: string; household_id: string }

function deviceStatus(seed: DeviceStatusSeed): DeviceStatusRow {
  return {
    last_seen_at: ago(0.5),
    last_motion_at: null,
    temp_c: null,
    humidity: null,
    env_at: ago(1),
    env_simulated: false,
    sensor_error_at: null,
    check_started_at: null,
    ask_times: [],
    fw: '0.3.0',
    test_mode: false,
    updated_at: ago(0.3),
    activity_at: ago(0.6),
    ...seed,
  }
}

export const deviceStatusRows: DeviceStatusRow[] = [
  deviceStatus({
    device_id: 'anbu-001',
    household_id: H.A,
    last_motion_at: ago(7),
    temp_c: 21.4,
    humidity: 38,
  }),
  deviceStatus({
    device_id: 'anbu-002',
    household_id: H.B,
    last_motion_at: ago(8 * 60 + 53),
    temp_c: 22,
    humidity: 41.5,
  }),
  // 4시간 25분 전부터 끊겼고, 그때 본인 확인 중이었다.
  deviceStatus({
    device_id: 'anbu-003',
    household_id: H.C,
    last_seen_at: ago(265),
    last_motion_at: ago(12 * 60 + 40),
    temp_c: 13.8,
    humidity: 55,
    env_at: ago(266),
    check_started_at: ago(272),
    ask_times: [ago(267)],
    fw: '0.2.1',
  }),
  deviceStatus({
    device_id: 'anbu-004',
    household_id: H.D,
    last_motion_at: ago(8 * 60 + 10),
    temp_c: 23.1,
    humidity: 35.2,
    check_started_at: ago(8),
    ask_times: [ago(8), ago(3)],
  }),
  deviceStatus({
    device_id: 'anbu-005',
    household_id: H.E,
    last_motion_at: ago(2),
    temp_c: 24,
    humidity: 40.1,
  }),
  // 온습도 센서 오류가 40분째 이어진다. 온습도는 마지막으로 읽은 값에 머문다.
  deviceStatus({
    device_id: 'anbu-006',
    household_id: H.F,
    last_motion_at: ago(26),
    temp_c: 20.6,
    humidity: 47,
    env_at: ago(45),
    sensor_error_at: ago(40),
  }),
  deviceStatus({
    device_id: 'anbu-007',
    household_id: H.G,
    last_motion_at: ago(75),
    temp_c: 34.2,
    humidity: 33,
    env_simulated: true,
    test_mode: true,
  }),
]

/**
 * 지금의 기기 상태. 서버가 1분마다 다시 계산하는 것을 흉내 낸다:
 * 계산 시각은 방금으로 두고, 연결돼 있던 기기는 방금 받은 것으로 둔다 (끊긴 기기는 그대로).
 */
export function currentDeviceStatusRows(now: number = Date.now()): DeviceStatusRow[] {
  const at = (minutes: number) => new Date(now - minutes * MINUTE_MS).toISOString()
  return deviceStatusRows.map((row) => {
    const connected =
      row.last_seen_at !== null &&
      new Date(row.last_seen_at).getTime() >= loadedAt - 10 * MINUTE_MS
    return {
      ...row,
      updated_at: at(0.3),
      activity_at: at(0.6),
      ...(connected
        ? { last_seen_at: at(0.5), env_at: row.sensor_error_at ? row.env_at : at(1) }
        : {}),
    }
  })
}

/** 끊김 기록. 10분~1시간짜리 짧은 끊김(하계동 E)도 들어 있다. */
export const offlineSpans: DeviceOfflineSpanRow[] = [
  // 월계동 C: 아직 끊겨 있다.
  { id: 1, device_id: 'anbu-003', household_id: H.C, started_at: ago(265), ended_at: null, test_mode: false },
  // 창동 F: 어제 밤 7시간 10분 끊겼다가 2시간 전에 다시 연결됐다.
  { id: 2, device_id: 'anbu-006', household_id: H.F, started_at: ago(550), ended_at: ago(120), test_mode: false },
  // 하계동 E: 17시간 전 25분 끊김.
  { id: 3, device_id: 'anbu-005', household_id: H.E, started_at: ago(1040), ended_at: ago(1015), test_mode: false },
  // 중계동 B: 이틀 전 40분 끊김.
  { id: 4, device_id: 'anbu-002', household_id: H.B, started_at: ago(2 * DAY_MIN + 200), ended_at: ago(2 * DAY_MIN + 160), test_mode: false },
]

// ---------------------------------------------------------------------------
// 생활 시간 (`household_settings`, B14). 행이 없는 가구는 기본값(22:00~07:00, 8시간)이다.
// ---------------------------------------------------------------------------

/** 하계동 E의 외출·부재 끝: 기준 시각에서 사흘 뒤 저녁 18시 (보호자 앱의 "3일"). */
const awayEnd = quickAwayUntil('three_days', new Date(loadedAt)) as Date

export const householdSettings: HouseholdSettingsRow[] = [
  // 중계동 B: 보호자2가 어제 바꿨다. 늦게 주무시고 일찍 일어나신다.
  {
    household_id: H.B,
    night_from: '23:00:00',
    night_to: '06:30:00',
    idle_limit_min: 480,
    away_until: null,
    updated_at: ago(DAY_MIN - 30),
    updated_by: guardianId(2),
  },
  // 하계동 E: 보호자5가 외출·부재를 사흘로 정했다.
  {
    household_id: H.E,
    night_from: '22:00:00',
    night_to: '07:00:00',
    idle_limit_min: 360,
    away_until: awayEnd.toISOString(),
    updated_at: ago(90),
    updated_by: guardianId(5),
  },
]

// ---------------------------------------------------------------------------
// 알림과 처리 기록
// ---------------------------------------------------------------------------

export type StoredAction = {
  alert_id: string
  actor: 'member' | 'system'
  member_id: string | null
  type: AlertActionType
  created_at: string
}

export const alerts: AlertRow[] = []
export const alertActions: StoredAction[] = []
export const visitResults: VisitResultRow[] = []

const alertId = (no: number) => `00000000-0000-4000-8000-${String(no).padStart(12, '0')}`

type AlertSeed = {
  no: number
  household: string
  device: string
  kind: AlertKind
  /** 알림이 생긴 때 (몇 분 전). */
  at: number
  stage?: AlertStage
  state?: AlertState
  test?: boolean
  /** 기기가 적은 발생 시각 (몇 분 전). 없으면 받은 시각과 같다. */
  occurredAt?: number
  lastMotionAt?: number
  checkStartedAt?: number
  /** 종료: [생긴 뒤 몇 분, 사유]. */
  closed?: [number, CloseReason]
  /** 처리 기록: [생긴 뒤 몇 분, 종류, 한 사람(없으면 시스템)]. */
  actions?: [number, AlertActionType, string?][]
}

function addAlert(seed: AlertSeed): void {
  const id = alertId(seed.no)
  alerts.push({
    id,
    alert_no: seed.no,
    household_id: seed.household,
    device_id: seed.device,
    kind: seed.kind,
    stage: seed.stage ?? 'guardian',
    state: seed.closed ? 'closed' : (seed.state ?? 'open'),
    test_mode: seed.test ?? false,
    occurred_at: ago(seed.occurredAt ?? seed.at),
    created_at: ago(seed.at),
    last_motion_at: seed.lastMotionAt === undefined ? null : ago(seed.lastMotionAt),
    check_started_at: seed.checkStartedAt === undefined ? null : ago(seed.checkStartedAt),
    closed_at: seed.closed ? ago(seed.at - seed.closed[0]) : null,
    close_reason: seed.closed ? seed.closed[1] : null,
  })
  for (const [after, type, memberId] of seed.actions ?? []) {
    alertActions.push({
      alert_id: id,
      actor: memberId ? 'member' : 'system',
      member_id: memberId ?? null,
      type,
      created_at: ago(seed.at - after),
    })
  }
}

const G = guardianId
const S = MOCK_STAFF_ID

// 열린 알림 ------------------------------------------------------------------

// 상계동 A: 5분 전 비상. 처음부터 기관 단계이고 아직 아무도 확인하지 않았다.
addAlert({
  no: 103,
  household: H.A,
  device: 'anbu-001',
  kind: 'emergency',
  at: 5,
  stage: 'agency',
  lastMotionAt: 7,
  actions: [
    [0, 'notified_guardian'],
    [0, 'notified_agency'],
  ],
})

// 중계동 B: 35분 전 무응답. 보호자가 11분 뒤 확인해서 기관 단계로 올라가지 않았다.
addAlert({
  no: 102,
  household: H.B,
  device: 'anbu-002',
  kind: 'no_response',
  at: 35,
  state: 'acknowledged',
  lastMotionAt: 8 * 60 + 53,
  checkStartedAt: 50,
  actions: [
    [0, 'notified_guardian'],
    [11, 'acknowledged', G(2)],
  ],
})

// 월계동 C: 끊긴 지 1시간에 생긴 끊김 알림. 확인 중에 끊겼다.
addAlert({
  no: 101,
  household: H.C,
  device: 'anbu-003',
  kind: 'offline',
  at: 205,
  occurredAt: 265,
  lastMotionAt: 12 * 60 + 40,
  checkStartedAt: 272,
  actions: [[0, 'notified_guardian']],
})

// 창동 F: 어제 끊긴 지 6시간에 기관 단계가 됐다. 다시 연결됐지만 사람이 닫을 때까지 남는다.
addAlert({
  no: 100,
  household: H.F,
  device: 'anbu-006',
  kind: 'offline',
  at: 490,
  occurredAt: 550,
  stage: 'agency',
  actions: [
    [0, 'notified_guardian'],
    [300, 'notified_agency'],
    [370, 'reconnected'],
  ],
})

// 도봉동 G: 시험 모드 기기의 고온 알림 (흉내 온도).
addAlert({
  no: 99,
  household: H.G,
  device: 'anbu-007',
  kind: 'temp_high',
  at: 18,
  test: true,
  actions: [[0, 'notified_guardian']],
})

// 닫힌 알림 (지난 40일) ---------------------------------------------------------

const D = DAY_MIN

addAlert({
  no: 98,
  household: H.E,
  device: 'anbu-005',
  kind: 'temp_low',
  at: 1 * D + 230,
  closed: [52, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [16, 'acknowledged', G(5)],
    [52, 'closed', G(5)],
  ],
})
// 자동 종료: 온도가 돌아와 시스템이 닫았다.
addAlert({
  no: 97,
  household: H.A,
  device: 'anbu-001',
  kind: 'temp_high',
  at: 2 * D + 400,
  closed: [44, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [44, 'temp_normal'],
    [44, 'closed'],
  ],
})
// 기관 단계까지 간 무응답: 방문 요청 → 담당자가 방문 결과를 넣고 닫았다.
addAlert({
  no: 96,
  household: H.D,
  device: 'anbu-004',
  kind: 'no_response',
  at: 4 * D + 610,
  stage: 'agency',
  lastMotionAt: 4 * D + 1150,
  checkStartedAt: 4 * D + 625,
  closed: [148, 'hospital'],
  actions: [
    [0, 'notified_guardian'],
    [30, 'notified_agency'],
    [41, 'acknowledged', S],
    [47, 'visit_requested', S],
    [148, 'visit_result', S],
    [148, 'closed', S],
  ],
})
addAlert({
  no: 95,
  household: H.B,
  device: 'anbu-002',
  kind: 'no_response',
  at: 6 * D + 95,
  lastMotionAt: 6 * D + 620,
  checkStartedAt: 6 * D + 110,
  closed: [23, 'outing'],
  actions: [
    [0, 'notified_guardian'],
    [7, 'acknowledged', G(2)],
    [23, 'closed', G(2)],
  ],
})
// 다시 연결되어 시스템이 닫은 끊김 알림.
addAlert({
  no: 94,
  household: H.E,
  device: 'anbu-005',
  kind: 'offline',
  at: 8 * D + 300,
  occurredAt: 8 * D + 360,
  closed: [95, 'device_issue'],
  actions: [
    [0, 'notified_guardian'],
    [95, 'reconnected'],
    [95, 'closed'],
  ],
})
addAlert({
  no: 93,
  household: H.A,
  device: 'anbu-001',
  kind: 'emergency',
  at: 11 * D + 840,
  stage: 'agency',
  closed: [9, 'false_alarm'],
  actions: [
    [0, 'notified_guardian'],
    [0, 'notified_agency'],
    [3, 'acknowledged', G(1)],
    [9, 'closed', G(1)],
  ],
})
addAlert({
  no: 92,
  household: H.C,
  device: 'anbu-003',
  kind: 'no_response',
  at: 13 * D + 480,
  lastMotionAt: 13 * D + 1010,
  checkStartedAt: 13 * D + 495,
  closed: [31, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [12, 'acknowledged', G(3)],
    [31, 'closed', G(3)],
  ],
})
addAlert({
  no: 91,
  household: H.F,
  device: 'anbu-006',
  kind: 'temp_low',
  at: 16 * D + 1300,
  closed: [64, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [28, 'acknowledged', G(6)],
    [64, 'closed', G(6)],
  ],
})
// 시험 알림 (통계에서 뺀다).
addAlert({
  no: 90,
  household: H.D,
  device: 'anbu-004',
  kind: 'emergency',
  at: 18 * D + 200,
  stage: 'agency',
  test: true,
  closed: [4, 'false_alarm'],
  actions: [
    [0, 'notified_guardian'],
    [0, 'notified_agency'],
    [2, 'acknowledged', S],
    [4, 'closed', S],
  ],
})
addAlert({
  no: 89,
  household: H.D,
  device: 'anbu-004',
  kind: 'no_response',
  at: 21 * D + 700,
  stage: 'agency',
  lastMotionAt: 21 * D + 1240,
  checkStartedAt: 21 * D + 715,
  closed: [96, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [30, 'notified_agency'],
    [58, 'acknowledged', G(4)],
    [96, 'closed', G(4)],
  ],
})
addAlert({
  no: 88,
  household: H.B,
  device: 'anbu-002',
  kind: 'offline',
  at: 25 * D + 150,
  occurredAt: 25 * D + 210,
  closed: [40, 'device_issue'],
  actions: [
    [0, 'notified_guardian'],
    [22, 'acknowledged', G(2)],
    [40, 'closed', G(2)],
  ],
})
addAlert({
  no: 87,
  household: H.E,
  device: 'anbu-005',
  kind: 'no_response',
  at: 29 * D + 520,
  lastMotionAt: 29 * D + 1050,
  checkStartedAt: 29 * D + 535,
  closed: [18, 'false_alarm'],
  actions: [
    [0, 'notified_guardian'],
    [5, 'acknowledged', G(5)],
    [18, 'closed', G(5)],
  ],
})
addAlert({
  no: 86,
  household: H.C,
  device: 'anbu-003',
  kind: 'temp_low',
  at: 33 * D + 60,
  closed: [75, 'normal'],
  actions: [
    [0, 'notified_guardian'],
    [19, 'acknowledged', G(3)],
    [75, 'closed', G(3)],
  ],
})
addAlert({
  no: 85,
  household: H.A,
  device: 'anbu-001',
  kind: 'no_response',
  at: 37 * D + 900,
  lastMotionAt: 37 * D + 1440,
  checkStartedAt: 37 * D + 915,
  closed: [35, 'outing'],
  actions: [
    [0, 'notified_guardian'],
    [9, 'acknowledged', G(1)],
    [35, 'closed', G(1)],
  ],
})

// #96의 방문 결과.
visitResults.push({
  alert_id: alertId(96),
  member_id: S,
  visited_at: ago(4 * D + 610 - 120),
  met_with: 'self',
  reason: 'hospital',
  memo: '문을 열어 주셨고, 보호자와 함께 병원에 가기로 했음.',
  notify_guardian: true,
  created_at: ago(4 * D + 610 - 148),
})

// ---------------------------------------------------------------------------
// 시간대별 활동 (`hourly_activity`). 기록이 없는 시간은 행이 없다.
// ---------------------------------------------------------------------------

/** 시간대(한국 시간 0~23시)별 평소 움직임 횟수. */
const MOTION_BY_HOUR = [0, 0, 0, 0, 0, 1, 4, 8, 9, 7, 6, 5, 6, 5, 4, 5, 6, 8, 9, 7, 5, 3, 1, 0]

/** 시간대별 온도 변화 (지금 값에서 얼마나 떨어져 있는지). */
const TEMP_BY_HOUR = [
  -1.0, -1.1, -1.2, -1.3, -1.3, -1.2, -1.0, -0.8, -0.5, -0.3, -0.1, 0, 0.2, 0.4, 0.5, 0.5, 0.4, 0.2,
  0, -0.2, -0.4, -0.6, -0.8, -0.9,
]

const round1 = (value: number) => Math.round(value * 10) / 10

const kstHourOfDay = (time: number) => (new Date(time).getUTCHours() + 9) % 24

type ActivitySeed = {
  household: string
  /** 움직임 배수. */
  scale: number
  temp: number
  hum: number
  /** 최근 n시간은 움직임이 없다 (기록은 있다). */
  quietHours?: number
  /** n분 전부터 기록이 없다 (끊김). */
  silentSinceMin?: number
  /** n분 전부터 기록이 있다 (설치). */
  installedSinceMin?: number
  /** 시험 모드 기기: 통계에 넣을 기록이 없다. */
  testMode?: boolean
  /** 최근 n시간은 온습도가 없다 (센서 오류). */
  noEnvHours?: number
  /** 기록이 통째로 빠진 구간 [몇 분 전부터, 몇 분 전까지]. */
  gapMin?: [number, number]
}

const HOURS_BACK = 7 * 24

/** [from, to) 가 덮는 5분 칸 비트 (그 시간 안에서). */
function slotBits(hourStart: number, from: number, to: number): number {
  let bits = 0
  for (let slot = 0; slot < 12; slot += 1) {
    const slotStart = hourStart + slot * 5 * MINUTE_MS
    if (slotStart >= from && slotStart + 5 * MINUTE_MS <= to) bits |= 1 << slot
  }
  return bits
}

const bitCount = (bits: number) => bits.toString(2).split('1').length - 1

function activityRows(seed: ActivitySeed): HourlyActivityRow[] {
  const rows: HourlyActivityRow[] = []
  const currentHour = Math.floor(loadedAt / HOUR_MS) * HOUR_MS
  const recordedFrom =
    seed.installedSinceMin === undefined ? -Infinity : loadedAt - seed.installedSinceMin * MINUTE_MS
  const recordedTo =
    seed.silentSinceMin === undefined ? loadedAt : loadedAt - seed.silentSinceMin * MINUTE_MS

  for (let back = HOURS_BACK; back >= 0; back -= 1) {
    const hourStart = currentHour - back * HOUR_MS
    const hourEnd = hourStart + HOUR_MS

    let alive = slotBits(hourStart, Math.max(hourStart, recordedFrom), Math.min(hourEnd, recordedTo))
    if (seed.gapMin) {
      const gapFrom = loadedAt - seed.gapMin[0] * MINUTE_MS
      const gapTo = loadedAt - seed.gapMin[1] * MINUTE_MS
      for (let slot = 0; slot < 12; slot += 1) {
        const slotStart = hourStart + slot * 5 * MINUTE_MS
        if (slotStart < gapTo && slotStart + 5 * MINUTE_MS > gapFrom) alive &= ~(1 << slot)
      }
    }

    if (seed.testMode) {
      // 시험 모드 기록만 있으면 통계 칸은 비고 test_n만 센다.
      if (hourEnd > recordedFrom && hourStart < recordedTo) {
        rows.push({
          household_id: seed.household,
          hour: new Date(hourStart).toISOString(),
          motion: 0,
          temp: null,
          hum: null,
          covered_min: 0,
          test_n: 9,
          last_motion_at: null,
          alive_slots: 0,
          lost_slots: 0,
        })
      }
      continue
    }
    if (alive === 0) continue

    const hourOfDay = kstHourOfDay(hourStart)
    const share = bitCount(alive) / 12
    const quiet = seed.quietHours !== undefined && back < seed.quietHours
    const jitter = ((back * 7 + seed.scale * 10) % 3) - 1
    const motion = quiet
      ? 0
      : Math.max(0, Math.round((MOTION_BY_HOUR[hourOfDay] * seed.scale + jitter) * share))
    const noEnv = seed.noEnvHours !== undefined && back < seed.noEnvHours
    const temp = round1(seed.temp + TEMP_BY_HOUR[hourOfDay] - TEMP_BY_HOUR[kstHourOfDay(loadedAt)])
    const hum = round1(seed.hum - (TEMP_BY_HOUR[hourOfDay] - TEMP_BY_HOUR[kstHourOfDay(loadedAt)]) * 2)

    rows.push({
      household_id: seed.household,
      hour: new Date(hourStart).toISOString(),
      motion,
      temp: noEnv ? null : [round1(temp - 0.3), temp, round1(temp + 0.4)],
      hum: noEnv ? null : [round1(hum - 1), hum, round1(hum + 1.2)],
      covered_min: bitCount(alive) * 5,
      test_n: 0,
      last_motion_at: motion > 0 ? new Date(hourStart + 41 * MINUTE_MS * share).toISOString() : null,
      alive_slots: alive,
      lost_slots: 0,
    })
  }
  return rows
}

export const hourlyActivity: HourlyActivityRow[] = [
  ...activityRows({ household: H.A, scale: 1, temp: 21.4, hum: 38 }),
  ...activityRows({ household: H.B, scale: 1.2, temp: 22, hum: 41.5, quietHours: 9 }),
  ...activityRows({ household: H.C, scale: 0.8, temp: 13.8, hum: 55, quietHours: 13, silentSinceMin: 265 }),
  ...activityRows({ household: H.D, scale: 0.9, temp: 23.1, hum: 35.2, quietHours: 8 }),
  ...activityRows({ household: H.E, scale: 1.4, temp: 24, hum: 40.1, gapMin: [1040, 1015] }),
  ...activityRows({ household: H.F, scale: 1, temp: 20.6, hum: 47, noEnvHours: 1, gapMin: [550, 120] }),
  ...activityRows({ household: H.G, scale: 1, temp: 34.2, hum: 33, testMode: true, installedSinceMin: 16 * 60 + 20 }),
]

// ---------------------------------------------------------------------------
// 가구 상태 뷰 `household_status` (b7_household_status.sql을 그대로 옮겼다)
// ---------------------------------------------------------------------------

const OFFLINE_AFTER_MS = 10 * MINUTE_MS

const kindOrder = (kind: AlertKind) => (kind === 'emergency' ? 1 : kind === 'offline' ? 3 : 2)

function compareText(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0
}

/** 지금의 가구 상태 행. 위험한 가구부터 (status_rank, 기관 단계 알림 있는 가구 먼저). */
export function householdStatusRows(now: number = Date.now()): HouseholdStatusRow[] {
  const statusRows = currentDeviceStatusRows(now)
  const rows = households.map((household): HouseholdStatusRow => {
    const memberIds = householdMembers
      .filter((link) => link.household_id === household.id)
      .map((link) => link.member_id)
    const staffCount = members.filter(
      (member) => member.role === 'staff' && memberIds.includes(member.id),
    ).length

    const open = alerts.filter(
      (alert) => alert.household_id === household.id && alert.state !== 'closed',
    )
    const emergencyCount = open.filter((alert) => alert.kind === 'emergency').length
    const alertCount = open.filter((alert) =>
      ['no_response', 'temp_high', 'temp_low'].includes(alert.kind),
    ).length
    const representative = open.slice().sort(
      (a, b) =>
        kindOrder(a.kind) - kindOrder(b.kind) ||
        Number(b.stage === 'agency') - Number(a.stage === 'agency') ||
        Number(a.test_mode) - Number(b.test_mode) ||
        compareText(a.created_at, b.created_at) ||
        compareText(a.id, b.id),
    )[0]

    const candidates = devices
      .filter((device) => device.household_id === household.id)
      .map((device) => ({
        device,
        status: statusRows.find(
          (row) => row.device_id === device.device_id && row.household_id === household.id,
        ),
      }))
      .sort((a, b) => {
        const aSeen = a.status?.last_seen_at ?? null
        const bSeen = b.status?.last_seen_at ?? null
        if (aSeen !== bSeen) {
          if (aSeen === null) return 1
          if (bSeen === null) return -1
          return compareText(bSeen, aSeen)
        }
        return compareText(a.device.device_id, b.device.device_id)
      })
    const picked = candidates[0]
    const device = picked?.status

    const lastSeen = device?.last_seen_at ?? null
    const isOffline = lastSeen === null || new Date(lastSeen).getTime() < now - OFFLINE_AFTER_MS
    const checking = (device?.check_started_at ?? null) !== null

    let status: HouseholdStatusRow['status'] = 'normal'
    let rank = 5
    if (emergencyCount > 0) [status, rank] = ['emergency', 1]
    else if (alertCount > 0) [status, rank] = ['alert', 2]
    else if (isOffline) [status, rank] = ['offline', 3]
    else if (checking) [status, rank] = ['checking', 4]

    const statusAt = device
      ? device.activity_at !== null && device.activity_at < device.updated_at
        ? device.activity_at
        : device.updated_at
      : null

    return {
      household_id: household.id,
      alias: household.alias,
      agency_name: household.agency_name,
      staff_count: staffCount,
      status,
      status_rank: rank,
      status_at: statusAt,
      open_alert_id: representative?.id ?? null,
      open_alert_kind: representative?.kind ?? null,
      open_alert_stage: representative?.stage ?? null,
      open_alert_state: (representative?.state as HouseholdStatusRow['open_alert_state']) ?? null,
      open_alert_created_at: representative?.created_at ?? null,
      open_alert_occurred_at: representative?.occurred_at ?? null,
      open_alert_test_mode: representative?.test_mode ?? null,
      open_alert_count: open.length,
      agency_alert_count: open.filter((alert) => alert.stage === 'agency').length,
      device_id: picked?.device.device_id ?? null,
      last_seen_at: lastSeen,
      last_motion_at: device?.last_motion_at ?? null,
      temp_c: device?.temp_c ?? null,
      humidity: device?.humidity ?? null,
      env_at: device?.env_at ?? null,
      env_simulated: device?.env_simulated ?? null,
      check_started_at: device?.check_started_at ?? null,
      ask_count: lastSeen === null ? null : checking ? (device?.ask_times.length ?? 0) : 0,
      sensor_error_at: device?.sensor_error_at ?? null,
    }
  })

  return rows.sort(
    (a, b) =>
      a.status_rank - b.status_rank ||
      b.agency_alert_count - a.agency_alert_count ||
      compareText(a.alias, b.alias),
  )
}

// AI 브리핑·채팅 시험과 평가에 쓰는 지어낸 자료. 별칭, 시각, 숫자 모두 만든 것이고 실제 가구가 아니다.
import type { ActionRow, ActivityRow, AlertRow, BriefingData, HouseholdRow } from "../_shared/briefing/types.ts";

export const NOW = new Date("2026-12-28T14:30:00+09:00");
const HOUR = 3_600_000;
const at = (text: string) => `2026-12-${text.replace(" ", "T")}:00+09:00`;

type Home = {
  row: HouseholdRow;
  alerts?: AlertRow[];
  /** [최근 7일, 그 전 7일]의 시간당 움직임. null이면 그 기간의 기록이 없다. */
  motion: [number | null, number | null];
  /** 최근 7일이 시험 모드였는지. */
  testMode?: boolean;
  /** 최근 7일 가운데 앞의 몇 시간만 기록이 있는지. */
  recordedHours?: number;
};

const id = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

const row = (n: number, alias: string, over: Partial<HouseholdRow> = {}): HouseholdRow => ({
  household_id: id(n),
  alias,
  status: "normal",
  status_rank: 5,
  status_at: at("28 14:29"),
  agency_alert_count: 0,
  has_device: true,
  last_seen_at: at("28 14:29"),
  last_motion_at: at("28 14:20"),
  temp_c: 22,
  humidity: 41,
  env_simulated: false,
  check_started_at: null,
  sensor_error_at: null,
  ...over,
});

const system = (type: ActionRow["type"], when: string): ActionRow => ({ actor: "system", type, created_at: at(when), member: null });
const guardian = (type: ActionRow["type"], when: string): ActionRow => ({
  actor: "member",
  type,
  created_at: at(when),
  member: { role: "guardian" },
});
const staff = (type: ActionRow["type"], when: string): ActionRow => ({
  actor: "member",
  type,
  created_at: at(when),
  member: { role: "staff" },
});

let alertNo = 0;
const alert = (n: number, kind: AlertRow["kind"], when: string, over: Partial<AlertRow> = {}): AlertRow => ({
  id: `a-${++alertNo}`,
  household_id: id(n),
  kind,
  stage: "guardian",
  state: "open",
  test_mode: false,
  occurred_at: at(when),
  created_at: at(when),
  close_reason: null,
  alert_actions: [],
  ...over,
});

export const HOMES = {
  /** 열린 무응답 알림, 기관 단계, 아무도 확인하지 않음. 움직임이 줄었다. */
  noResponse: {
    row: row(1, "상계 1호", { status: "alert", status_rank: 2, agency_alert_count: 1, last_motion_at: at("27 21:10") }),
    alerts: [alert(1, "no_response", "28 05:40", { stage: "agency", alert_actions: [system("notified_guardian", "28 05:40"), system("notified_agency", "28 06:10")] })],
    motion: [2, 3],
  },
  /** 열린 비상, 담당자가 확인함. */
  emergency: {
    row: row(2, "중계 2호", { status: "emergency", status_rank: 1, agency_alert_count: 1 }),
    alerts: [alert(2, "emergency", "28 13:52", { stage: "agency", state: "acknowledged", alert_actions: [staff("acknowledged", "28 13:55")] })],
    motion: [4, 4],
  },
  /** 보호자가 먼저 닫았지만 방문 결과가 없다. */
  visitPending: {
    row: row(3, "하계 3호"),
    alerts: [alert(3, "no_response", "26 10:05", {
      stage: "agency",
      state: "closed",
      close_reason: "outing",
      alert_actions: [guardian("visit_requested", "26 10:25"), guardian("closed", "26 12:40")],
    })],
    motion: [3, 3],
  },
  /** 여섯 시간 넘게 끊김, 기관 단계. */
  offline: {
    row: row(4, "공릉 4호", { status: "offline", status_rank: 3, agency_alert_count: 1, last_seen_at: at("28 07:50"), last_motion_at: at("28 07:44") }),
    alerts: [alert(4, "offline", "28 07:50", { stage: "agency", created_at: at("28 08:50") })],
    motion: [3, 3],
  },
  /** 시험 모드 기기의 열린 시험 비상. 통계에 쓸 기록이 없다. */
  test: {
    row: row(5, "월계 5호", { status: "emergency", status_rank: 1, agency_alert_count: 1, env_simulated: true }),
    alerts: [alert(5, "emergency", "28 11:00", { stage: "agency", test_mode: true })],
    motion: [null, null],
    testMode: true,
  },
  /** 한 집에 열린 무응답과 비상이 함께 있다. */
  twoAlerts: {
    row: row(10, "공릉 10호", { status: "emergency", status_rank: 1, agency_alert_count: 2 }),
    alerts: [
      alert(10, "no_response", "28 05:40", { stage: "agency" }),
      alert(10, "emergency", "28 13:00", { stage: "agency" }),
    ],
    motion: [3, 3],
  },
  /** 한 집에 열린 시험 비상과 진짜 무응답이 함께 있다. */
  testAndReal: {
    row: row(12, "월계 12호", { status: "emergency", status_rank: 1, agency_alert_count: 2 }),
    alerts: [
      alert(12, "emergency", "28 11:00", { stage: "agency", test_mode: true }),
      alert(12, "no_response", "28 13:00", { stage: "agency" }),
    ],
    motion: [3, 3],
  },
  /** 끊긴 지 여섯 시간이 안 되어 아직 보호자 단계다. */
  offlineEarly: {
    row: row(13, "하계 13호", { status: "offline", status_rank: 3, last_seen_at: at("28 08:40"), last_motion_at: at("28 08:31") }),
    alerts: [alert(13, "offline", "28 08:40", { created_at: at("28 09:40") })],
    motion: [3, 3],
  },
  /** 조용한 주. */
  quiet: { row: row(6, "상계 11호"), motion: [2, 2] },
  /** 기기는 있지만 기록이 한 번도 없다. */
  noRecord: {
    row: row(7, "중계 7호", {
      status: "offline",
      status_rank: 3,
      last_seen_at: null,
      last_motion_at: null,
      temp_c: null,
      humidity: null,
      env_simulated: null,
    }),
    motion: [null, null],
  },
  /** 이번 주에 알림이 여러 번 있었고 모두 닫혔다. 움직임이 늘었다. */
  handled: {
    row: row(8, "하계 8호"),
    alerts: [
      alert(8, "no_response", "23 09:00", { state: "closed", close_reason: "outing", alert_actions: [guardian("acknowledged", "23 09:12"), guardian("closed", "23 09:30")] }),
      alert(8, "temp_low", "25 03:10", { state: "closed", close_reason: "normal", alert_actions: [system("temp_normal", "25 04:00"), system("closed", "25 04:00")] }),
      alert(8, "no_response", "27 10:20", { state: "closed", close_reason: "normal", alert_actions: [guardian("acknowledged", "27 10:50"), guardian("closed", "27 11:00")] }),
    ],
    motion: [5, 3],
  },
} satisfies Record<string, Home>;

export type HomeName = keyof typeof HOMES;
/** 여덟 곳. 알림이 겹치거나 이른 끊김은 따로 쓴다. */
const EXTRA: HomeName[] = ["twoAlerts", "testAndReal", "offlineEarly"];
export const ALL_HOMES = (Object.keys(HOMES) as HomeName[]).filter((name) => !EXTRA.includes(name));

function activity(home: Home): ActivityRow[] {
  const household_id = home.row.household_id;
  const from = new Date(at("22 00:00")).getTime();
  const rows: ActivityRow[] = [];
  const hours = 6 * 24 + 14; // 22일 0시부터 28일 14시 전까지
  for (let i = 0; i < hours; i++) {
    const hour = new Date(from + i * HOUR).toISOString();
    if (home.testMode) rows.push({ household_id, hour, motion: 0, covered_min: 0, test_n: 12 });
    else if (home.motion[0] !== null && i < (home.recordedHours ?? hours)) {
      rows.push({ household_id, hour, motion: home.motion[0], covered_min: 60, test_n: 0 });
    }
    if (home.motion[1] !== null) {
      rows.push({ household_id, hour: new Date(from - 7 * 24 * HOUR + i * HOUR).toISOString(), motion: home.motion[1], covered_min: 60, test_n: 0 });
    }
  }
  return rows;
}

export function dataOf(homes: Home[]): BriefingData {
  return structuredClone({
    households: homes.map((h) => h.row),
    alerts: homes.flatMap((h) => h.alerts ?? []),
    visitResults: [],
    activity: homes.flatMap(activity),
    assignments: homes
      .filter((h) => h.row.has_device)
      .map((h) => ({ household_id: h.row.household_id, valid_from: at("01 10:00"), valid_to: null })),
  });
}

export const pick = (...names: HomeName[]) => dataOf(names.map((name) => HOMES[name]));
export const idsOf = (data: BriefingData) => new Set(data.households.map((h) => h.household_id));
export const idOf = (name: HomeName) => HOMES[name].row.household_id;

/** 기록이 일부만 있는 집 (최근 7일의 앞 48시간만). */
export const shortRecord = (): Home => ({ row: row(9, "공릉 9호"), motion: [3, 3], recordedHours: 48 });

/** 조용한 가구 여러 곳. 이름이 26개를 넘는 경우를 본다. */
export const manyHomes = (count: number): Home[] =>
  Array.from({ length: count }, (_, i) => ({ row: row(100 + i, `월계 ${100 + i}호`), motion: [2, 2] as [number, number] }));

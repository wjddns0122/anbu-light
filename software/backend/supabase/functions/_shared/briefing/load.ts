// 조회 도구. 호출자의 로그인 토큰으로 만든 연결을 받아 BriefingData를 채운다. 볼 수 있는 집은 DB의 접근 정책(RLS)이 정한다.
// 열은 이름으로 적는다. 전화번호, 메모, 보호자 이름, 방문 결과의 내용은 읽지 않는다. device_id는 있는지만 보고 버린다.
// 하나라도 빠짐없이 읽지 못하면 LoadError로 끝낸다. 있는 것만 주면 "0건", "모두 정상"으로 읽힌다.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { DAY_MS, HOUR_MS, kstDay, kstDayStart } from "./format.ts";
import type { ActivityRow, AlertRow, AssignmentRow, BriefingData, HouseholdRow, VisitResultRow } from "./types.ts";

/** 읽지 못한 표와 오류 코드만 담는다. DB가 준 글에는 자료가 섞일 수 있어 담지 않는다. */
export class LoadError extends Error {
  constructor(readonly table: string, code: string | undefined) {
    super(`${table}:${code && /^[A-Za-z0-9_]{1,20}$/.test(code) ? code : "unknown"}`);
    this.name = "LoadError";
  }
}

type Page = { data: unknown; error: { code?: string } | null; count: number | null };
/** from번째 줄부터 읽는 조회. 전체 줄 수를 함께 세고(count: "exact"), 순서가 하나로 정해져야 한다. */
type PageQuery = (from: number, to: number) => PromiseLike<Page>;

/** 한 번에 청하는 줄 수. 서버의 한도(max_rows)가 더 작아도 받은 만큼 이어서 읽는다. */
const PAGE = 1000;

/**
 * 빠짐없이 읽는다. API는 한도를 넘는 줄을 말없이 자르므로, 서버가 센 전체 수와 견준다.
 * 나누어 읽는 사이에 줄이 바뀌면 겹치거나 빠질 수 있다. 그러면 처음부터 한 번 더 읽고, 또 어긋나면 오류다.
 */
export async function readAll<T>(table: string, query: PageQuery, keyOf?: (row: T) => string): Promise<T[]> {
  const page = async (from: number) => {
    const { data, error, count } = await query(from, from + PAGE - 1);
    // 앞쪽을 읽는 사이에 줄이 줄어 이 자리가 없어졌다 (HTTP 416). 줄이 바뀐 것이므로 처음부터 다시 읽는다.
    if (error?.code === "PGRST103" && from > 0) return { rows: [], count: -1 };
    if (error) throw new LoadError(table, error.code);
    if (!Array.isArray(data) || count === null) throw new LoadError(table, "no_count");
    return { rows: data as T[], count };
  };
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const first = await page(0);
    const size = first.rows.length;
    if (size === first.count) return first.rows; // 한 번에 다 읽었으면 어긋날 수 없다
    if (size === 0) break;
    const starts = Array.from({ length: Math.ceil(first.count / size) - 1 }, (_, i) => (i + 1) * size);
    const rest = await Promise.all(starts.map(page));
    const rows = [first, ...rest].flatMap((p) => p.rows);
    const distinct = keyOf ? new Set(rows.map(keyOf)).size : rows.length;
    if (rows.length === first.count && distinct === first.count && rest.every((p) => p.count === first.count)) return rows;
  }
  throw new LoadError(table, "incomplete");
}

/** 브리핑과 채팅이 보는 첫 날(오늘을 넣어 최근 7일)의 0시, 한국 시간. */
const weekStart = (now: Date) => kstDayStart(kstDay(now) - 6);

const HOUSEHOLD_COLUMNS =
  "household_id, alias, status, status_rank, status_at, agency_alert_count, device_id, last_seen_at, last_motion_at, temp_c, humidity, env_simulated, check_started_at, sensor_error_at";

/** 호출자가 볼 수 있는 가구의 지금 상태. 대시보드 목록과 같은 순서다. */
export async function readHouseholds(db: SupabaseClient): Promise<HouseholdRow[]> {
  const rows = await readAll<Omit<HouseholdRow, "has_device"> & { device_id: string | null }>(
    "household_status",
    (from, to) =>
      db.from("household_status").select(HOUSEHOLD_COLUMNS, { count: "exact" })
        .order("status_rank").order("agency_alert_count", { ascending: false }).order("alias").order("household_id")
        .range(from, to),
    (row) => row.household_id,
  );
  return rows.map(({ device_id, ...row }) => ({ ...row, has_device: device_id !== null }));
}

// asked는 "방문을 요청한 적이 있는지"를 거르는 데만 쓴다. action_count로 처리 기록이 잘리지 않았는지 본다.
const ALERT_COLUMNS = "id, household_id, kind, stage, state, test_mode, occurred_at, created_at, close_reason, " +
  "alert_actions(actor, type, created_at, member:members(role)), action_count:alert_actions(count), " +
  "asked:alert_actions(type), visit_results(alert_id)";

type RawAlert = AlertRow & {
  action_count: { count: number }[];
  asked: unknown;
  visit_results: VisitResultRow | null;
};

/**
 * 최근 7일에 일어난 알림, 아직 열린 알림, 방문을 요청했는데 방문 결과가 없는 알림(닫힌 것 포함)과 그 처리 기록.
 * 조회 하나로 읽어 알림과 방문 결과가 서로 어긋나지 않는다.
 */
export async function readAlerts(db: SupabaseClient, now: Date): Promise<Pick<BriefingData, "alerts" | "visitResults">> {
  const since = new Date(weekStart(now)).toISOString();
  const scope = [
    "state.neq.closed",
    `occurred_at.gte.${since}`,
    `and(occurred_at.is.null,created_at.gte.${since})`,
    "and(asked.not.is.null,visit_results.is.null)",
  ].join(",");
  const rows = await readAll<RawAlert>(
    "alerts",
    (from, to) =>
      db.from("alerts").select(ALERT_COLUMNS, { count: "exact" })
        .eq("asked.type", "visit_requested").or(scope)
        .order("created_at").order("id").range(from, to),
    (row) => row.id,
  );
  if (rows.some((row) => row.alert_actions.length !== row.action_count[0]?.count)) throw new LoadError("alert_actions", "incomplete");
  return {
    alerts: rows.map(({ action_count: _count, asked: _asked, visit_results: _visit, ...alert }) => alert),
    visitResults: rows.flatMap((row) => row.visit_results ? [{ alert_id: row.id }] : []),
  };
}

/** 최근 7일과 그 전 7일의 시간대별 활동. 아직 끝나지 않은 시간은 쓰지 않으므로 읽지 않는다. */
export function readActivity(db: SupabaseClient, now: Date): Promise<ActivityRow[]> {
  const since = new Date(weekStart(now) - 7 * DAY_MS).toISOString();
  const until = new Date(Math.floor(now.getTime() / HOUR_MS) * HOUR_MS).toISOString();
  return readAll<ActivityRow>(
    "hourly_activity",
    (from, to) =>
      db.from("hourly_activity").select("household_id, hour, motion, covered_min, test_n", { count: "exact" })
        .gte("hour", since).lt("hour", until)
        .order("household_id").order("hour").range(from, to),
    (row) => `${row.household_id} ${row.hour}`,
  );
}

/** 기기를 놓은 기간. 앱에 열린 열에는 기본 키가 없어, 겹친 줄은 가리지 못하고 수만 견준다. */
export function readAssignments(db: SupabaseClient): Promise<AssignmentRow[]> {
  return readAll<AssignmentRow>(
    "device_assignments",
    (from, to) =>
      db.from("device_assignments").select("household_id, valid_from, valid_to", { count: "exact" })
        .order("household_id").order("valid_from").order("valid_to").range(from, to),
  );
}

/** 브리핑과 다섯 질문이 쓰는 자료 모두. */
export async function loadBriefingData(db: SupabaseClient, now: Date): Promise<BriefingData> {
  const [households, alerts, activity, assignments] = await Promise.all([
    readHouseholds(db),
    readAlerts(db, now),
    readActivity(db, now),
    readAssignments(db),
  ]);
  return { households, ...alerts, activity, assignments };
}

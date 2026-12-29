// 사실 문장. 서버가 조회 결과를 정해진 순서와 정해진 말로 쓴다. AI는 여기에 관여하지 않는다.
// 알림 시각, 보호자 확인 시간, 종료 사유, 시험 알림의 정의는 I3 5절과 대시보드 alert-view.ts·stats-view.ts를 따른다.
import { DAY_MS, dateText, durationText, fitParticle, HOUR_MS, kstDay, kstDayStart, minutesBetween, ms, timeText } from "./format.ts";
import type { ActionRow, ActivityRow, AlertKind, AlertRow, AssignmentRow, BriefingData, CloseReason, HouseholdRow } from "./types.ts";

/** 문장이 말하는 상태. 요약이 뜻을 뒤집지 않았는지 볼 때 쓴다 (check.ts). */
export type Tag =
  | AlertKind
  | `closed_${CloseReason}`
  | "temperature"
  | "agency"
  | "guardian_stage"
  | "unclosed"
  | "closed"
  | "unacked"
  | "guardian_ack"
  | "staff_ack"
  | "unknown_ack"
  | "visit_requested"
  | "visit_pending"
  | "visit_done"
  | "reconnected"
  | "lost_again"
  | "repeated"
  | "late_answer"
  | "temp_back"
  | "disconnected"
  | "connected"
  | "no_device"
  | "never_seen"
  | "checking"
  | "sensor"
  | "delayed"
  | "normal"
  | "test"
  | "no_alert"
  | "attention"
  | "no_attention"
  | "motion"
  | "no_motion"
  | "motion_up"
  | "motion_down"
  | "motion_same"
  | "no_record"
  | "record_short";

export type FactDraft = {
  /** 한 가구의 문장이면 그 가구, 여러 가구를 센 문장이면 null. */
  householdId: string | null;
  text: string;
  /** 기관이 할 일이 남았는지: 열린 기관 단계 알림, 또는 방문을 요청했는데 결과가 없는 알림. */
  todo: boolean;
  tags: Tag[];
};

export type Fact = FactDraft & {
  id: number;
  /** AI로 보내는 문장인지: 설정에 적힌 가구 가운데 할 일이 남은 집(앞에서 다섯 곳까지)의 알림과 기기 문장. */
  sendable: boolean;
  /** 서버가 요약의 첫머리에 그대로 쓰는 문장인지 (여러 집을 센 것). AI로 보내지 않는다. */
  headline: boolean;
};

export type BriefingKind = "daily" | "weekly";

/** 움직임을 견주거나 하루 평균을 말하려면 기록이 있어야 하는 비율. */
export const MIN_COVERAGE = 0.8;
const SERVER_DELAY_MINUTES = 3; // I3 3절 "서버 갱신 지연"
/** AI로 보내는 집의 수. 넘는 집은 서버가 요약 옆에 이름을 적는다. */
export const MAX_AI_HOMES = 5;
const WEEK_DAYS = 7;
const OFFLINE_MINUTES = 10; // PRD D5
/** 두 주를 견줄 때 한 시간의 기록이 이만큼(분)은 있어야 그 시간을 쓴다. */
const COMPARE_MIN = 50;

export const KIND_TEXT: Record<AlertKind, string> = {
  emergency: "비상",
  no_response: "무응답",
  temp_high: "온도 높음",
  temp_low: "온도 낮음",
  offline: "연결 끊김",
};
const REASON_TEXT: Record<CloseReason, string> = {
  normal: "정상",
  outing: "외출",
  hospital: "병원",
  ems: "119 이송",
  device_issue: "기기 문제",
  false_alarm: "오작동",
};
// 통계에서는 온도 높음·낮음을 하나로 센다 (대시보드 STATS_ALERT_KINDS와 같은 순서).
const KIND_GROUPS: { text: string; kinds: AlertKind[] }[] = [
  { text: "무응답", kinds: ["no_response"] },
  { text: "연결 끊김", kinds: ["offline"] },
  { text: "온도", kinds: ["temp_high", "temp_low"] },
  { text: "비상", kinds: ["emergency"] },
];

// ---------- 알림의 정의 (I3 5절) ----------

export const alertTime = (alert: AlertRow) => alert.occurred_at ?? alert.created_at;
const sortedActions = (alert: AlertRow) =>
  alert.alert_actions.slice().sort((a, b) => ms(a.created_at) - ms(b.created_at));
const isResponse = (action: ActionRow) =>
  action.actor === "member" && ["acknowledged", "visit_requested", "closed"].includes(action.type);
const hasAction = (alert: AlertRow, type: ActionRow["type"]) => alert.alert_actions.some((a) => a.type === type);

/** 알림이 생긴 뒤 보호자가 처음 확인하기까지 걸린 분. 담당자와 시스템의 기록은 넣지 않는다. */
export function guardianAckMinutes(alert: AlertRow): number | null {
  const action = sortedActions(alert).find((a) => isResponse(a) && a.member?.role === "guardian");
  return action ? minutesBetween(alert.created_at, action.created_at) : null;
}

export function median(values: number[]): number | null {
  if (values.length === 0) return null;
  const sorted = values.slice().sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

/** 방문을 요청했는데 방문 결과가 없는지. 닫힌 알림도 본다 (I3 10절 18번). */
export function awaitsVisitResult(alert: AlertRow, data: BriefingData): boolean {
  return hasAction(alert, "visit_requested") && !data.visitResults.some((r) => r.alert_id === alert.id);
}

/** 역할을 알 수 없는 사람(삭제된 사용자, 이전 구성원)만 확인했는지. 보호자 기록이 있으면 그것을 따른다. */
const ackedByUnknown = (alert: AlertRow) =>
  guardianAckMinutes(alert) === null && alert.alert_actions.some((a) => isResponse(a) && a.member === null);

const isUrgent = (alert: AlertRow) => alert.state !== "closed" && alert.stage === "agency";
const urgentAlerts = (row: HouseholdRow, data: BriefingData) =>
  data.alerts.filter((a) => a.household_id === row.household_id && isUrgent(a));

/**
 * 지금 확인이 필요한 집 (I3 10절 12번): 열린 기관 단계 알림이 있다.
 * 상태와 알림을 따로 읽어 그 사이에 어긋날 수 있으므로, 둘 가운데 하나만 그렇다고 해도 필요한 집으로 본다.
 */
export const needsAttention = (row: HouseholdRow, data: BriefingData) =>
  row.agency_alert_count > 0 || urgentAlerts(row, data).length > 0;

/**
 * I3 10절 12번: status_rank, 그다음 기관 단계 알림이 많은 가구. 같으면 받은 순서다. 상태가 늦으면 알림을 따른다.
 * 시험 비상도 status_rank가 1이라, 진짜 비상이 열린 집을 그보다 앞에 둔다.
 */
export function sortHouseholds(rows: HouseholdRow[], data: BriefingData): HouseholdRow[] {
  const keys = new Map(rows.map((row) => {
    const open = data.alerts.filter((a) => a.household_id === row.household_id && a.state !== "closed");
    const byAlert = open.some((a) => a.kind === "emergency") ? 1 : open.some((a) => a.kind !== "offline") ? 2 : 5;
    return [row, {
      calm: open.some((a) => a.kind === "emergency" && !a.test_mode) ? 0 : 1,
      rank: Math.min(row.status_rank, byAlert),
      agency: Math.max(row.agency_alert_count, urgentAlerts(row, data).length),
    }] as const;
  }));
  return rows.slice().sort((a, b) =>
    keys.get(a)!.calm - keys.get(b)!.calm || keys.get(a)!.rank - keys.get(b)!.rank || keys.get(b)!.agency - keys.get(a)!.agency);
}

const isConnected = (row: HouseholdRow, now: Date) =>
  row.has_device && row.last_seen_at !== null && minutesBetween(row.last_seen_at, now) <= OFFLINE_MINUTES;

// ---------- 가구 한 곳의 문장 ----------

const draft = (householdId: string | null, text: string, tags: Tag[], todo = false): FactDraft => ({
  householdId,
  text,
  todo,
  tags,
});

function alertFact(row: HouseholdRow, alert: AlertRow, data: BriefingData, now: Date): FactDraft {
  const last = (type: ActionRow["type"]) => sortedActions(alert).findLast((a) => a.type === type)?.created_at;
  const tags: Tag[] = [alert.kind];
  if (alert.test_mode) tags.push("test");
  const awaiting = awaitsVisitResult(alert, data);
  const closed = alert.state === "closed";
  const when = timeText(alertTime(alert));
  const name = `${alert.test_mode ? "시험 " : ""}${KIND_TEXT[alert.kind]} 알림`;
  // 끊김 알림의 시각은 알림이 생긴 때가 아니라 끊기기 전 마지막 수신이다 (I3 5절).
  const head = alert.kind === "offline" ? `마지막 수신 ${when} 뒤에 생긴 ${name}` : `${when}에 생긴 ${name}`;
  const parts: string[] = [];

  if (closed) {
    tags.push("closed");
    const reason = alert.close_reason;
    const how = alert.alert_actions.some((a) => a.type === "closed" && a.actor === "member") ||
        !hasAction(alert, "closed")
      ? "종료"
      : "자동 종료";
    if (reason) tags.push(`closed_${reason}`);
    const by = reason ? `${REASON_TEXT[reason]}${fitParticle(REASON_TEXT[reason], "으로")} ` : "";
    parts.push(`${head}이 ${by}${how}되었습니다.`);
    const minutes = guardianAckMinutes(alert);
    if (minutes !== null) {
      tags.push("guardian_ack");
      parts.push(`보호자가 확인하기까지 ${durationText(minutes)} 걸렸습니다.`);
    }
    if (awaiting) {
      tags.push("visit_requested", "visit_pending");
      parts.push("방문을 요청했고 방문 결과는 아직 없습니다.");
    }
  } else {
    tags.push("unclosed", alert.stage === "agency" ? "agency" : "guardian_stage");
    let state: string;
    if (awaiting) {
      tags.push("visit_requested", "visit_pending");
      state = "방문을 요청했고 방문 결과는 아직 없습니다";
    } else if (alert.state === "open") {
      tags.push("unacked");
      state = "아직 아무도 확인하지 않았습니다";
    } else if (hasAction(alert, "visit_result")) {
      tags.push("visit_done");
      state = "방문 결과가 입력되었고 아직 종료되지 않았습니다";
    } else {
      const roles = alert.alert_actions.filter((a) => a.type === "acknowledged").map((a) => a.member?.role);
      if (roles.includes("guardian")) tags.push("guardian_ack");
      else if (roles.includes("staff")) tags.push("staff_ack");
      else tags.push("unknown_ack");
      const who = roles.includes("guardian") ? "보호자가 " : roles.includes("staff") ? "담당자가 " : "누구인지 알 수 없는 사람이 ";
      state = `${who}확인했고 아직 종료되지 않았습니다`;
    }
    parts.push(`${head}이 ${alert.stage === "agency" ? "기관 단계" : "보호자 단계"}이고, ${state}.`);
    const repeated = last("emergency_repeated");
    if (repeated) {
      tags.push("repeated");
      parts.push(`${timeText(repeated)}에 비상 버튼을 다시 눌렀습니다.`);
    }
    // 같은 알림이 그 뒤에 또 열렸으면 "대답했습니다", "정상으로 돌아왔습니다"가 새 알림을 가리므로 쓰지 않는다.
    const newer = data.alerts.some((a) =>
      a.household_id === row.household_id && a.kind === alert.kind && a.state !== "closed" && ms(alertTime(a)) > ms(alertTime(alert))
    );
    const late = last("check_ok_late");
    if (late && !newer) {
      tags.push("late_answer");
      parts.push(`${timeText(late)}에 늦게 버튼을 눌러 대답했습니다.`);
    }
    const back = last("temp_normal");
    if (back && !newer) {
      tags.push("temp_back");
      parts.push(`${timeText(back)}에 온도가 정상으로 돌아왔습니다.`);
    }
    const reconnected = last("reconnected");
    if (reconnected && isConnected(row, now)) {
      tags.push("reconnected");
      parts.push("기기는 다시 연결되었습니다.");
    } else if (reconnected && row.last_seen_at) {
      tags.push("lost_again", "disconnected");
      parts.push(`기기는 ${timeText(reconnected)}에 다시 연결되었다가 또 끊겼고, 마지막 수신은 ${timeText(row.last_seen_at)}입니다.`);
    }
  }
  return draft(row.household_id, `${row.alias}: ${parts.join(" ")}`, tags, isUrgent(alert) || awaiting);
}

/** 지금 볼 알림: 열린 알림과 방문 결과를 기다리는 알림. 할 일이 남은 것부터, 먼저 생긴 순서. */
function currentAlertFacts(row: HouseholdRow, data: BriefingData, now: Date): FactDraft[] {
  const facts = data.alerts
    .filter((a) => a.household_id === row.household_id && (a.state !== "closed" || awaitsVisitResult(a, data)))
    .sort((a, b) => Number(isUrgent(b)) - Number(isUrgent(a)) || ms(alertTime(a)) - ms(alertTime(b)))
    .map((a) => alertFact(row, a, data, now));
  // 가구 상태와 알림을 따로 읽어 그 사이에 어긋나도, 확인이 필요한 집은 빠뜨리지 않는다.
  if (needsAttention(row, data) && !facts.some((f) => f.tags.includes("agency"))) {
    const text = `${row.alias}: 기관 단계 알림 ${row.agency_alert_count}건이 열려 있습니다.`;
    facts.unshift(draft(row.household_id, text, ["agency", "unclosed"], true));
  }
  return facts;
}

/** 한 집의 열린 알림 모두 (보호자 단계까지). 기관 단계가 먼저다. */
export const openAlertFacts = (row: HouseholdRow, data: BriefingData, now: Date): FactDraft[] =>
  currentAlertFacts(row, data, now).filter((f) => f.tags.includes("unclosed"));

/** 기기와 연결의 특이 사항. 없으면 빈 배열. */
function deviceFacts(row: HouseholdRow, now: Date): FactDraft[] {
  const facts: FactDraft[] = [];
  const add = (text: string, ...tags: Tag[]) => facts.push(draft(row.household_id, `${row.alias}: ${text}`, tags));
  if (!row.has_device) {
    add("등록된 기기가 없습니다.", "no_device");
    return facts;
  }
  if (row.last_seen_at === null) add("기기가 아직 한 번도 기록을 보내지 않았습니다.", "never_seen", "no_record");
  // 알림이 있으면 status는 alert·emergency라서, 끊김은 마지막 수신 시각으로 본다 (I3 3절, 10분).
  else if (!isConnected(row, now)) {
    const gap = durationText(minutesBetween(row.last_seen_at, now));
    const during = row.check_started_at ? " 본인 확인 중에 끊겼습니다." : "";
    add(`기기 연결이 끊겨 있습니다. 마지막 수신은 ${timeText(row.last_seen_at)}이고 ${gap} 지났습니다.${during}`, "disconnected", "offline", ...(during ? ["checking" as Tag] : []));
  } else if (row.check_started_at) {
    add(`${timeText(row.check_started_at)}부터 기기가 본인 확인을 하고 있습니다.`, "checking");
  }
  if (row.sensor_error_at) add("온습도 센서를 점검해야 합니다.", "sensor");
  if (row.status_at && minutesBetween(row.status_at, now) > SERVER_DELAY_MINUTES) {
    add("서버 갱신이 늦어져 지금 상태와 다를 수 있습니다.", "delayed");
  }
  return facts;
}

/** 기기에서 지금 기록이 오지 않는다는 문장 (끊김, 기록을 보낸 적 없음, 기기 없음). 기록이 오고 있으면 빈 배열. */
const silentDeviceFacts = (row: HouseholdRow, now: Date): FactDraft[] =>
  deviceFacts(row, now).filter((f) => f.tags.some((tag) => tag === "disconnected" || tag === "never_seen" || tag === "no_device"));

/** 한 가구의 지금 상태 (채팅 "○○ 댁은 지금 어때?"). */
export function householdStatusFacts(row: HouseholdRow, data: BriefingData, now: Date): FactDraft[] {
  const facts = [...currentAlertFacts(row, data, now), ...deviceFacts(row, now)];
  if (row.status === "normal" && facts.length === 0) {
    facts.push(draft(row.household_id, `${row.alias}: 정상입니다. 열린 알림이 없고 기기가 연결되어 있습니다.`, ["normal", "connected"]));
  }
  if (row.has_device && row.last_seen_at !== null) {
    facts.push(
      row.last_motion_at
        ? draft(row.household_id, `${row.alias}: 마지막 움직임 감지는 ${timeText(row.last_motion_at)}입니다.`, ["motion"])
        : draft(row.household_id, `${row.alias}: 움직임을 감지한 기록이 아직 없습니다.`, ["no_record"]),
    );
    if (row.temp_c !== null) {
      const humidity = row.humidity === null ? "" : `, 습도 ${Math.round(row.humidity)}%`;
      const label = row.env_simulated ? "시험으로 넣은 온도는" : "마지막으로 잰 실내 온도는";
      const text = `${row.alias}: ${label} ${row.temp_c.toFixed(1)}도${humidity}입니다.`;
      facts.push(draft(row.household_id, text, row.env_simulated ? ["temperature", "test"] : ["temperature"]));
    }
  }
  return facts;
}

// ---------- 움직임 (A1 설계 5.3절 "여러 시간을 묶은 값") ----------

type ActivityWindow = {
  /** 기기가 놓여 있던 지난 시간. */
  targetHours: number;
  windowHours: number;
  motion: number;
  coveredMin: number;
  testHours: number;
  hours: Map<number, ActivityRow>;
};

const spansOf = (data: BriefingData, householdId: string) =>
  data.assignments
    .filter((a: AssignmentRow) => a.household_id === householdId)
    .map((a) => ({ from: ms(a.valid_from), to: a.valid_to === null ? Infinity : ms(a.valid_to) }))
    .filter((s) => s.to > s.from);

function activityWindow(data: BriefingData, householdId: string, from: number, to: number): ActivityWindow {
  const spans = spansOf(data, householdId);
  const rows = new Map(data.activity.filter((r) => r.household_id === householdId).map((r) => [ms(r.hour), r]));
  const result: ActivityWindow = {
    targetHours: 0,
    windowHours: (to - from) / HOUR_MS,
    motion: 0,
    coveredMin: 0,
    testHours: 0,
    hours: new Map(),
  };
  for (let hour = from; hour < to; hour += HOUR_MS) {
    if (!spans.some((s) => s.from < hour + HOUR_MS && s.to > hour)) continue; // 설치 전 / 기기 없음
    result.targetHours += 1;
    const row = rows.get(hour);
    if (row && row.covered_min > 0) {
      result.motion += row.motion;
      result.coveredMin += row.covered_min;
      result.hours.set(hour, row);
    } else if (row && row.test_n > 0) result.testHours += 1;
  }
  return result;
}

const percent = (w: ActivityWindow) => `${Math.floor((w.coveredMin / (w.targetHours * 60)) * 100)}%`;
/** 기록이 있는 시간만으로 낸 하루 평균. 빈 시간을 0으로 채우지 않는다. */
function dailyAverage(w: ActivityWindow): number {
  const value = (w.motion / w.coveredMin) * 60 * 24;
  return value < 10 ? Math.round(value * 10) / 10 : Math.round(value);
}

/**
 * 최근 7일의 움직임을 그 전 7일과 견준다. 지금 진행 중인 시간은 뺀다.
 * 견줄 때는 두 주의 같은 요일, 같은 시간에 모두 기록이 있는 시간만 쓴다. 한쪽만 밤 기록이 비면 방향이 뒤집힐 수 있기 때문이다.
 */
export function activityFact(row: HouseholdRow, data: BriefingData, now: Date): FactDraft {
  const week = WEEK_DAYS * DAY_MS;
  const from = kstDayStart(kstDay(now) - (WEEK_DAYS - 1));
  const to = Math.floor(now.getTime() / HOUR_MS) * HOUR_MS;
  const current = activityWindow(data, row.household_id, from, to);
  const before = activityWindow(data, row.household_id, from - week, to - week);
  const say = (text: string, ...tags: Tag[]) => draft(row.household_id, `${row.alias}: ${text}`, tags);
  const installed = Math.min(...spansOf(data, row.household_id).map((s) => s.from));

  const justNow = spansOf(data, row.household_id).find((s) => s.from >= to && s.from <= now.getTime());
  if (current.targetHours === 0 && justNow) {
    return say(`${timeText(new Date(justNow.from))}에 기기를 놓아 아직 한 시간 단위의 움직임 기록이 없습니다.`, "no_record");
  }
  if (current.targetHours === 0) return say("최근 7일에 놓인 기기가 없어 움직임 기록이 없습니다.", "no_device", "no_record");
  if (current.coveredMin === 0) {
    if (current.testHours === current.targetHours) {
      return say("최근 7일은 시험 모드라 통계에 쓸 움직임 기록이 없습니다.", "no_record", "test");
    }
    const test = current.testHours > 0
      ? ` 기록 없는 시간은 ${current.targetHours - current.testHours}시간, 시험 모드는 ${current.testHours}시간입니다.`
      : "";
    return say(`최근 7일 움직임 기록이 없어 활동을 알 수 없습니다.${test}`, "no_record");
  }
  const tags: Tag[] = current.motion === 0 ? ["no_motion"] : ["motion"];
  if (current.coveredMin < current.windowHours * 60 * MIN_COVERAGE) {
    const recorded = durationText(current.coveredMin);
    const why = installed > from
      ? `${timeText(new Date(installed))}에 기기를 놓았습니다. 그 뒤 기록이 있는 시간은 ${recorded}`
      : `최근 7일은 기록이 부족합니다. 기록이 있는 시간은 ${recorded}`;
    return say(`${why}이고, 그동안 움직임 감지는 ${current.motion}회입니다. 그 전 7일과 견주지 않았습니다.`, ...tags, "record_short");
  }
  const average = `최근 7일 움직임은 하루 평균 ${dailyAverage(current)}회이고, 기록이 있는 시간은 ${percent(current)}입니다.`;
  let shared = 0;
  let thisWeek = 0;
  let lastWeek = 0;
  for (const [hour, row] of current.hours) {
    const past = before.hours.get(hour - week);
    if (!past || row.covered_min < COMPARE_MIN || past.covered_min < COMPARE_MIN) continue;
    shared += 1;
    thisWeek += row.motion;
    lastWeek += past.motion;
  }
  if (shared < current.windowHours * MIN_COVERAGE) {
    const why = installed > from - week
      ? `${timeText(new Date(installed))}에 기기를 놓아`
      : "두 주에 모두 기록이 있는 시간이 부족해";
    return say(`${average} ${why} 그 전 7일과 견주지 않았습니다.`, ...tags, "record_short");
  }
  const [compared, direction]: [string, Tag] = thisWeek > lastWeek
    ? [`${lastWeek}회보다 많습니다`, "motion_up"]
    : thisWeek < lastWeek
    ? [`${lastWeek}회보다 적습니다`, "motion_down"]
    : [`${lastWeek}회와 같습니다`, "motion_same"];
  return say(
    `${average} 두 주에 모두 기록이 있는 ${shared}시간끼리 견주면 최근 7일은 ${thisWeek}회로, 그 전 7일의 ${compared}.`,
    ...tags,
    direction,
  );
}

// ---------- 여러 가구를 센 문장 ----------

type Range = { firstDay: number; text: string };
const inRange = (alert: AlertRow, range: Range) => kstDay(alertTime(alert)) >= range.firstDay;

const weekRange = (now: Date): Range => {
  const firstDay = kstDay(now) - (WEEK_DAYS - 1);
  return { firstDay, text: `최근 7일(${dateText(new Date(kstDayStart(firstDay)))}부터 ${dateText(now)}까지)` };
};
const sinceYesterday = (now: Date): Range => {
  const firstDay = kstDay(now) - 1;
  return { firstDay, text: `${dateText(new Date(kstDayStart(firstDay)))} 0시부터 지금까지` };
};

const kindCounts = (alerts: AlertRow[]) =>
  KIND_GROUPS.map((g) => ({ text: g.text, n: alerts.filter((a) => g.kinds.includes(a.kind)).length }))
    .filter((c) => c.n > 0)
    .map((c) => `${c.text} ${c.n}건`)
    .join(", ");
const alertTags = (alerts: AlertRow[]): Tag[] => [
  ...new Set(alerts.flatMap((a): Tag[] => a.kind.startsWith("temp") ? [a.kind, "temperature"] : [a.kind])),
];

/** 기간의 알림 수와 종료 사유. 시험 알림은 빼고, 뺀 수를 적는다 (I3 1절 7번). */
function alertStatFacts(rows: HouseholdRow[], data: BriefingData, range: Range, prefix: string, householdId: string | null): FactDraft[] {
  const ids = new Set(rows.map((r) => r.household_id));
  const all = data.alerts.filter((a) => ids.has(a.household_id) && inRange(a, range));
  const list = all.filter((a) => !a.test_mode);
  const tests = all.length - list.length;
  const excluded = tests > 0 ? ` 시험 알림 ${tests}건은 세지 않았습니다.` : "";
  const testTag: Tag[] = tests > 0 ? ["test"] : [];
  if (list.length === 0) {
    return [draft(householdId, `${prefix}${range.text} 알림이 없었습니다.${excluded}`, ["no_alert", ...testTag])];
  }
  const facts = [
    draft(householdId, `${prefix}${range.text} 알림은 ${list.length}건입니다 (${kindCounts(list)}).${excluded}`, [...alertTags(list), ...testTag]),
  ];
  const closed = list.filter((a) => a.state === "closed");
  const open = list.length - closed.length;
  const reasons = (Object.keys(REASON_TEXT) as CloseReason[])
    .map((reason) => ({ reason, n: closed.filter((a) => a.close_reason === reason).length }))
    .filter((c) => c.n > 0);
  const closedText = closed.length === 0
    ? "이 가운데 종료된 알림은 아직 없습니다."
    : `이 가운데 종료된 알림은 ${closed.length}건입니다 (${reasons.map((c) => `${REASON_TEXT[c.reason]} ${c.n}건`).join(", ")}).`;
  const openText = open > 0 ? ` 종료되지 않은 알림은 ${open}건입니다.` : "";
  facts.push(draft(householdId, `${prefix}${closedText}${openText}`, [
    ...(closed.length > 0 ? ["closed" as Tag] : []),
    ...(open > 0 ? ["unclosed" as Tag] : []),
    ...reasons.map((c): Tag => `closed_${c.reason}`),
  ]));
  const agency = list.filter((a) => a.stage === "agency");
  const emergencies = agency.filter((a) => a.kind === "emergency").length;
  // "이 가운데"로 이으면 바로 앞의 종료되지 않은 알림에서 센 것으로 읽힌다. 무엇에서 센 것인지 적는다.
  const base = `${prefix}이 기간의 알림 ${list.length}건 가운데 기관 단계까지 간 것은 `;
  facts.push(
    agency.length === 0
      ? draft(householdId, `${base}없습니다.`, [])
      : draft(householdId, `${base}${agency.length}건입니다${emergencies > 0 ? ` (비상 ${emergencies}건 포함)` : ""}.`, ["agency"]),
  );
  return facts;
}

function ackFact(rows: HouseholdRow[], data: BriefingData, range: Range, prefix: string, householdId: string | null): FactDraft[] {
  const ids = new Set(rows.map((r) => r.household_id));
  const list = data.alerts.filter((a) => ids.has(a.household_id) && inRange(a, range) && !a.test_mode);
  if (list.length === 0) return [];
  const minutes = list.map(guardianAckMinutes).filter((v): v is number => v !== null);
  const middle = median(minutes);
  const unknown = list.filter(ackedByUnknown).length;
  const note = unknown > 0 ? ` 누가 확인했는지 알 수 없는 알림은 ${unknown}건입니다.` : "";
  const tags: Tag[] = unknown > 0 ? ["unknown_ack"] : [];
  if (middle === null) {
    const text = unknown > 0 ? "보호자가 확인한 것으로 남은 알림은 없습니다." : "이 기간의 알림 가운데 보호자가 확인한 것은 없습니다.";
    return [draft(householdId, prefix + text + note, ["unacked", ...tags])];
  }
  const text = minutes.length === 1
    ? `보호자가 확인한 알림은 1건이고, 확인하기까지 ${durationText(middle)} 걸렸습니다.`
    : `보호자가 확인한 알림은 ${minutes.length}건이고, 확인하기까지 걸린 시간의 중앙값은 ${durationText(middle)}입니다.`;
  return [draft(householdId, prefix + text + note, ["guardian_ack", ...tags])];
}

function overviewFact(rows: HouseholdRow[], data: BriefingData, now: Date): FactDraft {
  const attention = rows.filter((row) => needsAttention(row, data)).length;
  const ids = new Set(rows.map((r) => r.household_id));
  const waiting = new Set(
    data.alerts.filter((a) => ids.has(a.household_id) && awaitsVisitResult(a, data)).map((a) => a.household_id),
  ).size;
  const parts = [
    `${timeText(now)} 기준, 맡은 가구 ${rows.length}곳 가운데 지금 확인이 필요한 집은 ${attention > 0 ? `${attention}곳입니다` : "없습니다"}.`,
    ...(waiting > 0 ? [`방문을 요청했고 방문 결과가 아직 없는 집은 ${waiting}곳입니다.`] : []),
  ];
  const tags: Tag[] = [
    attention > 0 ? "attention" : "no_attention",
    ...(waiting > 0 ? ["visit_pending" as Tag, "visit_requested" as Tag] : []),
  ];
  return draft(null, parts.join(" "), tags);
}

/** 지금 기록이 오지 않는 집 (끊김, 기록을 보낸 적 없음, 기기 없음). 이름이 없으면 지켜보고 있는 집으로 읽힌다. */
function silentFact(rows: HouseholdRow[], now: Date): FactDraft[] {
  const silent = rows.filter((row) => !isConnected(row, now));
  if (silent.length === 0) return [];
  const names = silent.map((row) => row.alias).join(", ");
  return [draft(null, `기기에서 지금 기록이 오지 않는 집은 ${silent.length}곳입니다: ${names}.`, ["disconnected", "no_record"])];
}

// ---------- 채팅이 쓰는 묶음 ----------

/**
 * 지금 확인이 필요한 집 (열린 기관 단계 알림이 있는 집).
 * 없을 때 "없습니다"만 주면 이상 없음으로 읽힌다. 무엇을 센 것인지 밝히고 보호자 단계의 열린 알림을 함께 준다.
 * 있을 때는 그 밖에 보호자 단계 알림이 열린 집의 이름만 적는다. 기록이 오지 않는 집은 있든 없든 적는다.
 */
export function attentionFacts(data: BriefingData, now: Date): FactDraft[] {
  const rows = sortHouseholds(data.households, data).filter((row) => needsAttention(row, data));
  const silent = silentFact(sortHouseholds(data.households, data), now);
  const early = sortHouseholds(data.households, data).filter((row) => !needsAttention(row, data))
    .map((row) => ({ row, facts: openAlertFacts(row, data, now) })).filter(({ facts }) => facts.length > 0);
  if (rows.length === 0) {
    return [
      draft(null, "기관 단계 알림이 열린 집은 없습니다.", ["no_attention"]),
      ...silent,
      ...(early.length > 0 ? [draft(null, `보호자 단계 알림이 열린 집은 ${early.length}곳입니다.`, ["guardian_stage", "unclosed"])] : []),
      ...early.flatMap(({ facts }) => facts),
    ];
  }
  return [
    draft(null, `지금 확인이 필요한 집은 ${rows.length}곳입니다.`, ["attention"]),
    ...rows.flatMap((row) => [
      ...openAlertFacts(row, data, now),
      ...deviceFacts(row, now).filter((f) => f.tags.includes("disconnected")),
    ]),
    ...(early.length > 0
      ? [draft(null, `그 밖에 보호자 단계 알림이 열린 집은 ${early.length}곳입니다: ${early.map(({ row }) => row.alias).join(", ")}.`, ["guardian_stage", "unclosed"])]
      : []),
    ...silent,
  ];
}

export function visitPendingFacts(data: BriefingData, only: HouseholdRow[] | null): FactDraft[] {
  const facts = sortHouseholds(only ?? data.households, data).flatMap((row) =>
    data.alerts
      .filter((a) => a.household_id === row.household_id && awaitsVisitResult(a, data))
      .sort((a, b) => ms(alertTime(a)) - ms(alertTime(b)))
      .map((a) => {
        const asked = sortedActions(a).find((x) => x.type === "visit_requested")!;
        const test = a.test_mode ? "시험 " : "";
        const text = `${row.alias}: ${timeText(asked.created_at)}에 방문을 요청했고 방문 결과는 아직 없습니다 (${test}${KIND_TEXT[a.kind]} 알림).`;
        return draft(row.household_id, text, ["visit_requested", "visit_pending", a.kind], true);
      })
  );
  if (facts.length === 0) {
    const name = only ? `${only.map((r) => r.alias).join(", ")}: ` : "";
    return [draft(null, `${name}방문을 요청하고 방문 결과를 기다리는 알림은 없습니다.`, [])];
  }
  const homes = new Set(facts.map((f) => f.householdId)).size;
  return only ? facts : [draft(null, `방문 결과가 아직 없는 집은 ${homes}곳입니다.`, ["visit_pending"]), ...facts];
}

/**
 * 한 집의 최근 활동. 주간 평균이 지금 일을 가리지 않게 열린 알림을 먼저 적고, 지금 기록이 오지 않으면 그것도 적는다.
 * 외출로 설정했거나 끊김 알림을 닫은 집은 열린 알림이 없어, 적지 않으면 "그 전 7일과 같습니다"만 남는다.
 */
export const activityFacts = (row: HouseholdRow, data: BriefingData, now: Date): FactDraft[] => [
  ...openAlertFacts(row, data, now),
  ...silentDeviceFacts(row, now),
  activityFact(row, data, now),
];

/** 최근 7일의 알림. 가구를 주면 그 가구만 센다. 0건이면 기록이 오지 않는 집을 함께 적는다. 적지 않으면 이상 없음으로 읽힌다. */
export function weeklyAlertFacts(data: BriefingData, now: Date, only: HouseholdRow | null): FactDraft[] {
  const rows = only ? [only] : data.households;
  const range = weekRange(now);
  const prefix = only ? `${only.alias}: ` : "";
  const id = only?.household_id ?? null;
  const stats = alertStatFacts(rows, data, range, prefix, id);
  if (!stats[0].tags.includes("no_alert")) return [...stats, ...ackFact(rows, data, range, prefix, id)];
  const silent = only
    ? silentDeviceFacts(only, now)
    : silentFact(sortHouseholds(rows, data), now);
  return [...stats, ...silent];
}

// ---------- 브리핑 ----------

/** 모든 가구를 센 문장. headline은 요약의 첫머리에도 그대로 쓴다. */
function groupFacts(kind: BriefingKind, rows: HouseholdRow[], data: BriefingData, now: Date): (FactDraft & { headline: boolean })[] {
  const stats = alertStatFacts(rows, data, kind === "daily" ? sinceYesterday(now) : weekRange(now), "", null);
  const mark = (facts: FactDraft[], headline: boolean) => facts.map((f) => ({ ...f, headline }));
  const shown = kind === "daily" ? 1 : 2; // 주간은 종료 사유까지 첫머리에 쓴다
  return [
    ...mark([overviewFact(rows, data, now), ...silentFact(rows, now), ...stats.slice(0, shown)], true),
    ...mark(stats.slice(shown), false),
    ...(kind === "weekly" ? mark(ackFact(rows, data, weekRange(now), "", null), false) : []),
  ];
}

/** 지난 일: 오늘 브리핑은 처리된 알림, 주간 브리핑은 알림 수와 움직임. */
function pastFacts(kind: BriefingKind, row: HouseholdRow, data: BriefingData, now: Date): FactDraft[] {
  if (kind === "weekly") {
    const week = data.alerts.filter((a) => a.household_id === row.household_id && !a.test_mode && inRange(a, weekRange(now)));
    const count = week.length > 0
      ? [draft(row.household_id, `${row.alias}: 최근 7일 알림은 ${week.length}건입니다 (${kindCounts(week)}).`, alertTags(week))]
      : [];
    return [...count, activityFact(row, data, now)];
  }
  // 시험 알림은 지금 상태에만 나오고 지난 일에는 넣지 않는다.
  return data.alerts
    .filter((a) =>
      a.household_id === row.household_id && a.state === "closed" && !a.test_mode &&
      inRange(a, sinceYesterday(now)) && !awaitsVisitResult(a, data)
    )
    .sort((a, b) => ms(alertTime(a)) - ms(alertTime(b)))
    .map((a) => alertFact(row, a, data, now));
}

/** 브리핑의 사실 문장. 가구를 센 문장이 먼저 오고, 가구별 문장이 I3의 정렬 순서로 온다. */
export function briefingFacts(kind: BriefingKind, data: BriefingData, now: Date, allowed: ReadonlySet<string>): Fact[] {
  const rows = sortHouseholds(data.households, data);
  let homes = 0;
  return [
    ...groupFacts(kind, rows, data, now).map((f) => ({ ...f, sendable: false })),
    ...rows.flatMap((row) => {
      const current = [...currentAlertFacts(row, data, now), ...deviceFacts(row, now)];
      const sendable = allowed.has(row.household_id) && current.some((f) => f.todo) && homes < MAX_AI_HOMES;
      if (sendable) homes += 1;
      return [
        ...current.map((f) => ({ ...f, sendable, headline: false })),
        ...pastFacts(kind, row, data, now).map((f) => ({ ...f, sendable: false, headline: false })),
      ];
    }),
  ].map((fact, i) => ({ id: i + 1, ...fact }));
}

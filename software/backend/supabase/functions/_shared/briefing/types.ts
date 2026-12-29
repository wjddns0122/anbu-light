// AI 브리핑·채팅의 입력. I3 조회 결과(software/backend/docs/I3_조회_제안.md 3·5·7절)와 열 이름이 같다.
// 전화번호, 메모, 보호자 이름, 기기 번호는 여기에 칸이 없다. 조회하는 쪽도 읽지 않는다.
// I3와 다른 곳은 하나다. device_id 대신 기기가 있는지만 has_device로 받는다.

export type HouseholdStatus = "emergency" | "alert" | "offline" | "checking" | "normal";
export type AlertKind = "emergency" | "no_response" | "temp_high" | "temp_low" | "offline";
export type AlertStage = "guardian" | "agency";
export type AlertState = "open" | "acknowledged" | "visit_requested" | "closed";
export type CloseReason = "normal" | "outing" | "hospital" | "ems" | "device_issue" | "false_alarm";

/** `household_status` 뷰의 한 줄. */
export type HouseholdRow = {
  household_id: string;
  alias: string;
  status: HouseholdStatus;
  status_rank: number;
  status_at: string | null;
  agency_alert_count: number;
  /** device_id가 null이 아닌지. */
  has_device: boolean;
  last_seen_at: string | null;
  last_motion_at: string | null;
  temp_c: number | null;
  humidity: number | null;
  env_simulated: boolean | null;
  check_started_at: string | null;
  sensor_error_at: string | null;
};

export type ActionRow = {
  actor: "member" | "system";
  type:
    | "notified_guardian"
    | "notified_agency"
    | "acknowledged"
    | "visit_requested"
    | "closed"
    | "visit_result"
    | "emergency_repeated"
    | "temp_normal"
    | "check_ok_late"
    | "reconnected";
  created_at: string;
  /** 사람 기록인데 null이면 역할을 알 수 없는 사람 (삭제된 사용자, 이전 구성원). */
  member: { role: "guardian" | "staff" } | null;
};

/** `alerts`와 처리 기록. */
export type AlertRow = {
  id: string;
  household_id: string;
  kind: AlertKind;
  stage: AlertStage;
  state: AlertState;
  test_mode: boolean;
  occurred_at: string | null;
  created_at: string;
  close_reason: CloseReason | null;
  alert_actions: ActionRow[];
};

export type VisitResultRow = { alert_id: string };

/** `hourly_activity`. 기록이 없는 시간은 행이 없다. */
export type ActivityRow = {
  household_id: string;
  hour: string;
  motion: number;
  covered_min: number;
  test_n: number;
};

export type AssignmentRow = { household_id: string; valid_from: string; valid_to: string | null };

/**
 * 한 번 조회한 결과. 알림은 다음을 모두 담는다: 최근 7일에 일어난 것, 아직 열린 것,
 * 방문을 요청했는데 방문 결과가 없는 것(닫힌 것 포함). 활동은 최근 14일이다.
 */
export type BriefingData = {
  households: HouseholdRow[];
  alerts: AlertRow[];
  visitResults: VisitResultRow[];
  activity: ActivityRow[];
  assignments: AssignmentRow[];
};

// B6 보호자 푸시의 처리 부분. 외부 연결(DB, Google 인증, fetch)은 PushDeps로 받아 단위 시험에서 흉내 낸다.
// 설계: software/backend/docs/B6_푸시.md

export const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
// 앱이 만드는 알림 채널 ID (중요도 높음). 앱과 같은 값을 쓴다.
export const ANDROID_CHANNEL_ID = "anbu_alerts";
export const NOTIFIED_GUARDIAN = "notified_guardian";
// 시험 모드 기기(펌웨어 TEST_MODE)의 알림도 보호자에게 보낸다. 확정 (2026-12-17, 구승민).
// 제목 앞에 "[시험]"을 붙이고 data.test_mode로 알린다 (12.17 통합 테스트 1을 시험 모드 기기로 할 수 있다).
// 바꿀 때는 이 값만 false로 바꾼다.
export const SEND_TEST_MODE_ALERTS = true;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_RETRY_WAIT_MS = 10_000;
// FCM 응답을 기다리는 시간. 지나면 실패로 본다 (FCM이 받았는지는 알 수 없다).
const FCM_TIMEOUT_MS = 10_000;
// 알림 푸시는 토큰을 잡기 전부터 이 시간 안에만 FCM에 보낸다. DB가 토큰을 잡아 두는 50초(claim_alert_push)보다
// 짧아야 다음 호출과 겹쳐 같은 휴대폰에 두 번 보내지 않는다.
export const SEND_BUDGET_MS = 40_000;

export type Alert = {
  id: string;
  household_id: string;
  alias: string;
  kind: string;
  stage: string;
  state: string;
  test_mode: boolean;
  created_at: string;
  occurred_at: string | null;
};

// 방문 결과(visit_results)와 그 알림. 메모는 읽지 않는다 (푸시에 넣지 않는다).
export type VisitResult = {
  alert: Alert;
  reason: string;
  visited_at: string;
  notify_guardian: boolean;
};

export type ServiceAccount = { project_id: string; client_email: string; private_key: string };

export type PushDeps = {
  loadAlert(id: string): Promise<Alert | null>;
  loadVisitResult(alertId: string): Promise<VisitResult | null>;
  // 방문 결과 푸시는 한 결과에 한 번만 보낸다. 보내기 전에 visit_result_pushes에 행을 넣어 자리를 잡는다.
  // 이미 행이 있으면(보냈거나 다른 호출이 보내는 중) false.
  claimVisitResultPush(alertId: string): Promise<boolean>;
  // 한 명에게도 못 보냈으면 자리를 지워, 다시 저장할 때 다시 시도하게 한다.
  releaseVisitResultPush(alertId: string): Promise<void>;
  // 그 가구에 연결된 보호자(members.role = 'guardian')의 토큰. 담당자는 대시보드로 본다.
  loadGuardianTokens(householdId: string): Promise<string[]>;
  // 알림 푸시를 보낼 토큰을 잡는다. 이번 차례에 이미 보냈거나 다른 호출이 보내는 중인 토큰은 빠진다.
  // 차례는 알림이 만들어질 때와, 비상 버튼을 다시 눌러 다시 알릴 때 시작한다 (B6 문서 2.3절).
  // retry이면 누가 확인했거나 이번 차례가 시작된 지 1시간이 지난 알림의 토큰도 주지 않는다.
  claimAlertPush(alertId: string, retry: boolean): Promise<string[]>;
  // FCM이 받은 토큰을 적는다. 이번 차례에 처음이면 notified_guardian 처리 기록도 남긴다. 다시 불러도 결과가 같다.
  markAlertPushSent(alertId: string, token: string): Promise<void>;
  deleteTokens(tokens: string[]): Promise<void>;
  recordAction(alertId: string, type: string): Promise<void>;
  // FCM 설정이 없으면 null. 토큰이 하나도 없으면 설정 없이도 끝낸다.
  fcm: { projectId: string; accessToken(): Promise<string> } | null;
  fetch: typeof fetch;
  sleep(ms: number): Promise<void>;
  now(): number;
  // 기본값은 SEND_TEST_MODE_ALERTS. 시험에서 두 경우를 모두 보려고 받는다.
  sendTestModeAlerts?: boolean;
};

export type PushResult = {
  alert_id: string;
  // not_requested·already_sent는 방문 결과 푸시에만, acknowledged·nothing_to_send는 알림 푸시에만 있다.
  // nothing_to_send: 이미 다 보냈거나, 다른 호출이 보내는 중이거나, 다시 보낼 때가 지났다.
  skipped?:
    | "closed"
    | "acknowledged"
    | "test_mode"
    | "no_tokens"
    | "nothing_to_send"
    | "not_requested"
    | "already_sent";
  sent: number;
  removed: number;
  failed: number;
};

const TEXT: Record<string, { title: string; body: (alias: string) => string }> = {
  emergency: { title: "비상 버튼", body: (a) => `${a}에서 비상 버튼을 눌렀습니다. 바로 확인해 주세요.` },
  no_response: { title: "응답 없음", body: (a) => `${a}: 오래 움직임이 없어 확인을 요청했지만 응답이 없습니다.` },
  temp_high: { title: "고온 주의", body: (a) => `${a}: 실내 온도가 높습니다. 확인해 주세요.` },
  temp_low: { title: "저온 주의", body: (a) => `${a}: 실내 온도가 낮습니다. 확인해 주세요.` },
  offline: { title: "연결 끊김", body: (a) => `${a}: 기기 연결이 끊겼습니다. 전원과 Wi-Fi를 확인해 주세요.` },
};
const FALLBACK_TEXT = { title: "새 알림", body: (a: string) => `${a}: 새 알림이 있습니다.` };

// 방문 결과 푸시의 사유 표기 (PRD 5장의 종료 사유, 대시보드와 같은 말).
const VISIT_RESULT_TITLE = "방문 결과";
const REASON_LABEL: Record<string, string> = {
  normal: "정상",
  outing: "외출",
  hospital: "병원",
  ems: "119 이송",
  device_issue: "기기 문제",
  false_alarm: "오작동",
};

export function parseServiceAccount(json: string | undefined): ServiceAccount | null {
  if (!json) return null;
  try {
    const v = JSON.parse(json);
    if (typeof v?.project_id === "string" && typeof v?.client_email === "string" && typeof v?.private_key === "string") {
      return { project_id: v.project_id, client_email: v.client_email, private_key: v.private_key };
    }
  } catch {
    // 형식이 틀리면 설정이 없는 것으로 본다. 값은 로그에 남기지 않는다.
  }
  return null;
}

// 데이터베이스 웹훅 모양의 본문({type, table, record: {id}})에서 알림 ID를 꺼낸다.
// type은 새 알림이면 INSERT, 예약 작업(private.retry_alert_pushes)이 다시 부르거나 비상 버튼을 다시 눌렀으면
// (private.request_repeated_emergency_push) RETRY다.
export function parseAlertId(body: unknown): string | null {
  const b = body as { type?: unknown; table?: unknown; record?: { id?: unknown } } | null;
  if ((b?.type !== "INSERT" && b?.type !== "RETRY") || b?.table !== "alerts") return null;
  const id = b.record?.id;
  return typeof id === "string" && UUID.test(id) ? id : null;
}

// 방문 결과 저장({type: INSERT·UPDATE, table: visit_results, record: {alert_id}})에서 알림 ID를 꺼낸다.
export function parseVisitResultAlertId(body: unknown): string | null {
  const b = body as { type?: unknown; table?: unknown; record?: { alert_id?: unknown } } | null;
  if ((b?.type !== "INSERT" && b?.type !== "UPDATE") || b?.table !== "visit_results") return null;
  const id = b.record?.alert_id;
  return typeof id === "string" && UUID.test(id) ? id : null;
}

export function bearerMatches(header: string | null, secret: string): boolean {
  if (!secret || !header?.startsWith("Bearer ")) return false;
  const a = new TextEncoder().encode(header.slice("Bearer ".length));
  const b = new TextEncoder().encode(secret);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

// 보호자에게 가는 푸시는 모두 같은 틀이다. 보호자가 바로 봐야 하므로 절전 중인 폰도 깨운다.
// 알림을 항상 띄우므로 강등되지 않는다.
const ANDROID = { priority: "high", notification: { channel_id: ANDROID_CHANNEL_ID } };

// FCM HTTP v1 메시지. data 값은 모두 문자열이어야 한다. data.type으로 푸시 종류를 가른다.
export function buildMessage(alert: Alert, token: string) {
  const text = TEXT[alert.kind] ?? FALLBACK_TEXT;
  const prefix = alert.test_mode ? "[시험] " : "";
  const data: Record<string, string> = {
    type: "alert",
    alert_id: alert.id,
    household_id: alert.household_id,
    kind: alert.kind,
    stage: alert.stage,
    test_mode: String(alert.test_mode),
    created_at: alert.created_at,
  };
  if (alert.occurred_at) data.occurred_at = alert.occurred_at;
  return {
    message: {
      token,
      notification: { title: prefix + text.title, body: text.body(alert.alias) },
      data,
      android: ANDROID,
    },
  };
}

// 방문 결과 푸시. 메모 원문은 넣지 않는다 (개인정보와 길이). 앱은 data.alert_id로 알림 상세를 열고
// visit_results를 다시 읽는다.
export function buildVisitResultMessage(result: VisitResult, token: string) {
  const { alert } = result;
  const prefix = alert.test_mode ? "[시험] " : "";
  const label = REASON_LABEL[result.reason];
  const body = label
    ? `${alert.alias}: 담당자가 방문했습니다. 결과: ${label}`
    : `${alert.alias}: 담당자가 방문 결과를 남겼습니다.`;
  return {
    message: {
      token,
      notification: { title: prefix + VISIT_RESULT_TITLE, body },
      data: {
        type: "visit_result",
        alert_id: alert.id,
        household_id: alert.household_id,
        reason: result.reason,
        test_mode: String(alert.test_mode),
        visited_at: result.visited_at,
      } as Record<string, string>,
      android: ANDROID,
    },
  };
}

type Outcome = "sent" | "invalid_token" | "failed";

// FCM 오류 분류 (https://firebase.google.com/docs/reference/fcm/rest/v1/ErrorCode).
// UNREGISTERED, SENDER_ID_MISMATCH, 토큰 칸의 INVALID_ARGUMENT는 다시 쓸 수 없는 토큰이다.
export function classifyFcmError(status: number, body: unknown): "invalid_token" | "retry" | "fail" {
  const error = (body as { error?: { status?: string; details?: unknown[] } } | null)?.error;
  const details = Array.isArray(error?.details) ? error.details as Record<string, unknown>[] : [];
  const fcmCode = details.find((d) => typeof d?.errorCode === "string")?.errorCode ?? error?.status;
  const tokenField = details.some((d) =>
    Array.isArray(d?.fieldViolations) &&
    (d.fieldViolations as { field?: string }[]).some((v) => v?.field === "message.token")
  );
  if (status === 404 || fcmCode === "UNREGISTERED" || fcmCode === "SENDER_ID_MISMATCH") return "invalid_token";
  if (fcmCode === "INVALID_ARGUMENT" && tokenField) return "invalid_token";
  if (status === 429 || status >= 500) return "retry";
  return "fail";
}

function retryWait(res: Response): number {
  const seconds = Number(res.headers.get("Retry-After"));
  return Number.isFinite(seconds) && seconds > 0 ? Math.min(seconds * 1000, MAX_RETRY_WAIT_MS) : 1000;
}

type Build = (token: string) => unknown;

type SendOptions = {
  // 이 시각(deps.now)이 지나면 FCM에 보내지 않는다.
  deadline?: number;
  // FCM이 받은 직후에 부른다. 다른 토큰을 기다리지 않으므로, 함수가 도중에 멈춰도 받은 휴대폰은 기록에 남는다.
  onSent?: (token: string) => Promise<void>;
};

async function sendOne(deps: PushDeps, build: Build, token: string, deadline = Infinity): Promise<Outcome> {
  const fcm = deps.fcm!;
  const url = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(fcm.projectId)}/messages:send`;
  const body = JSON.stringify(build(token));
  // 429·5xx는 한 번만 다시 보낸다 (1분 목표 안에서 끝낸다).
  for (let attempt = 1; attempt <= 2; attempt++) {
    let res: Response;
    try {
      const accessToken = await fcm.accessToken();
      const left = deadline - deps.now();
      if (left <= 0) return "failed";
      res = await deps.fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${accessToken}` },
        body,
        signal: AbortSignal.timeout(Math.min(FCM_TIMEOUT_MS, left)),
      });
    } catch (e) {
      console.error("fcm request error", (e as Error).name);
      if (attempt === 2) return "failed";
      await deps.sleep(1000);
      continue;
    }
    if (res.ok) {
      await res.body?.cancel().catch(() => {});
      return "sent";
    }
    const json = await res.json().catch(() => null);
    const kind = classifyFcmError(res.status, json);
    if (kind === "invalid_token") return "invalid_token";
    // 토큰은 로그에 남기지 않는다.
    console.error("fcm error", res.status, (json as { error?: { status?: string } } | null)?.error?.status ?? "");
    if (kind === "fail" || attempt === 2) return "failed";
    await deps.sleep(retryWait(res));
  }
  return "failed";
}

// 새 알림의 첫 푸시와 다시 보내기·다시 알리기(retry). 어느 휴대폰에 보낼지는 DB가 정한다 (claimAlertPush).
// 실패는 따로 적지 않는다. 잡아 둔 시간이 지나면 예약 작업이 다시 부른다.
export async function pushAlert(deps: PushDeps, alert: Alert, retry = false): Promise<PushResult> {
  const result: PushResult = { alert_id: alert.id, sent: 0, removed: 0, failed: 0 };
  if (alert.state === "closed") return { ...result, skipped: "closed" };
  if (retry && alert.state !== "open") return { ...result, skipped: "acknowledged" };
  if (alert.test_mode && !(deps.sendTestModeAlerts ?? SEND_TEST_MODE_ALERTS)) return { ...result, skipped: "test_mode" };

  const tokens = await guardianTokens(deps, alert.household_id);
  if (tokens.length === 0) return { ...result, skipped: "no_tokens" };

  // 잡기 전에 잰다. DB가 잡은 시각보다 늘 이르므로 잡아 둔 시간을 넘겨 보내지 않는다.
  const deadline = deps.now() + SEND_BUDGET_MS;
  const claimed = await deps.claimAlertPush(alert.id, retry);
  if (claimed.length === 0) return { ...result, skipped: "nothing_to_send" };

  // 한 명에게라도 보냈으면 markAlertPushSent가 처리 기록을 남긴다 (I3 제안 5절의 notified_guardian, member_id 없음).
  return {
    ...result,
    ...await sendAll(deps, claimed, (t) => buildMessage(alert, t), {
      deadline,
      onSent: (t) => markSent(deps, alert.id, t),
    }),
  };
}

// 보냄을 적지 못하면 다음 호출이 같은 휴대폰에 다시 보내므로 두 번 더 시도한다.
async function markSent(deps: PushDeps, alertId: string, token: string): Promise<void> {
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      return await deps.markAlertPushSent(alertId, token);
    } catch (e) {
      console.error("mark_alert_push_sent failed", alertId, (e as Error).message);
      if (attempt < 3) await deps.sleep(500);
    }
  }
}

// 받는 사람은 알림 푸시와 방문 결과 푸시가 같다: 그 가구의 보호자 토큰 모두.
async function guardianTokens(deps: PushDeps, householdId: string): Promise<string[]> {
  const tokens = [...new Set(await deps.loadGuardianTokens(householdId))];
  if (tokens.length > 0 && !deps.fcm) throw new Error("fcm_config");
  return tokens;
}

async function sendAll(deps: PushDeps, tokens: string[], build: Build, options: SendOptions = {}) {
  const outcomes = await Promise.all(tokens.map(async (t) => {
    const outcome = await sendOne(deps, build, t, options.deadline);
    if (outcome === "sent") await options.onSent?.(t);
    return outcome;
  }));
  const invalid = tokens.filter((_, i) => outcomes[i] === "invalid_token");
  if (invalid.length) await deps.deleteTokens(invalid);
  return {
    sent: outcomes.filter((o) => o === "sent").length,
    removed: invalid.length,
    failed: outcomes.filter((o) => o === "failed").length,
  };
}

// 방문 결과 푸시. 알림은 보통 이미 닫혀 있으므로(결과를 넣으면 닫힌다) 알림 상태는 보지 않는다.
export async function pushVisitResult(deps: PushDeps, visit: VisitResult): Promise<PushResult> {
  const { alert } = visit;
  const result: PushResult = { alert_id: alert.id, sent: 0, removed: 0, failed: 0 };
  // 요청이 온 뒤 "보호자에게 알림"을 끄고 다시 저장했으면 보내지 않는다.
  if (!visit.notify_guardian) return { ...result, skipped: "not_requested" };
  if (alert.test_mode && !(deps.sendTestModeAlerts ?? SEND_TEST_MODE_ALERTS)) return { ...result, skipped: "test_mode" };

  const tokens = await guardianTokens(deps, alert.household_id);
  if (tokens.length === 0) return { ...result, skipped: "no_tokens" };
  if (!await deps.claimVisitResultPush(alert.id)) return { ...result, skipped: "already_sent" };

  try {
    Object.assign(result, await sendAll(deps, tokens, (t) => buildVisitResultMessage(visit, t)));
  } finally {
    if (result.sent === 0) await deps.releaseVisitResultPush(alert.id);
  }
  if (result.sent > 0) await deps.recordAction(alert.id, NOTIFIED_GUARDIAN);
  return result;
}

const reply = (status: number, body: unknown) => Response.json(body, { status });

export async function handle(req: Request, deps: PushDeps, webhookSecret: string): Promise<Response> {
  if (req.method !== "POST") return reply(405, { error: "method" });
  if (!bearerMatches(req.headers.get("Authorization"), webhookSecret)) return reply(401, { error: "unauthorized" });

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return reply(400, { error: "json" });
  }
  const visitAlertId = parseVisitResultAlertId(body);
  const alertId = parseAlertId(body) ?? visitAlertId;
  if (!alertId) return reply(400, { error: "alert_id" });

  try {
    if (visitAlertId) {
      const visit = await deps.loadVisitResult(visitAlertId);
      if (!visit) return reply(404, { error: "visit_result_not_found" });
      return reply(200, await pushVisitResult(deps, visit));
    }
    const alert = await deps.loadAlert(alertId);
    if (!alert) return reply(404, { error: "alert_not_found" });
    return reply(200, await pushAlert(deps, alert, (body as { type?: unknown }).type === "RETRY"));
  } catch (e) {
    const message = (e as Error).message === "fcm_config" ? "fcm_config" : "internal";
    console.error("push failed", alertId, message);
    return reply(500, { error: message });
  }
}

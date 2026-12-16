// B6 보호자 푸시의 처리 부분. 외부 연결(DB, Google 인증, fetch)은 PushDeps로 받아 단위 시험에서 흉내 낸다.
// 설계: software/backend/docs/B6_푸시.md

export const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
// 앱이 만드는 알림 채널 ID (중요도 높음). 앱과 같은 값을 쓴다.
export const ANDROID_CHANNEL_ID = "anbu_alerts";
export const NOTIFIED_GUARDIAN = "notified_guardian";
// 시험 모드 기기(펌웨어 TEST_MODE)의 알림도 보호자에게 보낼지. 결정 대기 (2026-12-16, 구승민).
// 권장안: 보내되 제목 앞에 "[시험]"을 붙이고 data.test_mode로 알린다 (12.17 통합 테스트 1을 시험 모드 기기로 할 수 있다).
// 보내지 않기로 하면 이 값만 false로 바꾼다.
export const SEND_TEST_MODE_ALERTS = true;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_RETRY_WAIT_MS = 10_000;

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

export type ServiceAccount = { project_id: string; client_email: string; private_key: string };

export type PushDeps = {
  loadAlert(id: string): Promise<Alert | null>;
  // 그 가구에 연결된 보호자(members.role = 'guardian')의 토큰. 담당자는 대시보드로 본다.
  loadGuardianTokens(householdId: string): Promise<string[]>;
  deleteTokens(tokens: string[]): Promise<void>;
  recordAction(alertId: string, type: string): Promise<void>;
  // FCM 설정이 없으면 null. 토큰이 하나도 없으면 설정 없이도 끝낸다.
  fcm: { projectId: string; accessToken(): Promise<string> } | null;
  fetch: typeof fetch;
  sleep(ms: number): Promise<void>;
  // 기본값은 SEND_TEST_MODE_ALERTS. 시험에서 두 경우를 모두 보려고 받는다.
  sendTestModeAlerts?: boolean;
};

export type PushResult = {
  alert_id: string;
  skipped?: "closed" | "test_mode" | "no_tokens";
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
export function parseAlertId(body: unknown): string | null {
  const b = body as { type?: unknown; table?: unknown; record?: { id?: unknown } } | null;
  if (b?.type !== "INSERT" || b?.table !== "alerts") return null;
  const id = b.record?.id;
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

// FCM HTTP v1 메시지. data 값은 모두 문자열이어야 한다.
export function buildMessage(alert: Alert, token: string) {
  const text = TEXT[alert.kind] ?? FALLBACK_TEXT;
  const prefix = alert.test_mode ? "[시험] " : "";
  const data: Record<string, string> = {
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
      android: {
        // 보호자 알림은 모두 바로 확인해야 하므로 절전 중인 폰도 깨운다. 알림을 항상 띄우므로 강등되지 않는다.
        priority: "high",
        notification: { channel_id: ANDROID_CHANNEL_ID },
      },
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

async function sendOne(deps: PushDeps, alert: Alert, token: string): Promise<Outcome> {
  const fcm = deps.fcm!;
  const url = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(fcm.projectId)}/messages:send`;
  const body = JSON.stringify(buildMessage(alert, token));
  // 429·5xx는 한 번만 다시 보낸다 (1분 목표 안에서 끝낸다).
  for (let attempt = 1; attempt <= 2; attempt++) {
    let res: Response;
    try {
      res = await deps.fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${await fcm.accessToken()}` },
        body,
      });
    } catch (e) {
      console.error("fcm request error", (e as Error).name);
      if (attempt === 2) return "failed";
      await deps.sleep(1000);
      continue;
    }
    if (res.ok) {
      await res.body?.cancel();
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

export async function pushAlert(deps: PushDeps, alert: Alert): Promise<PushResult> {
  const result: PushResult = { alert_id: alert.id, sent: 0, removed: 0, failed: 0 };
  if (alert.state === "closed") return { ...result, skipped: "closed" };
  if (alert.test_mode && !(deps.sendTestModeAlerts ?? SEND_TEST_MODE_ALERTS)) return { ...result, skipped: "test_mode" };

  const tokens = [...new Set(await deps.loadGuardianTokens(alert.household_id))];
  if (tokens.length === 0) return { ...result, skipped: "no_tokens" };
  if (!deps.fcm) throw new Error("fcm_config");

  const outcomes = await Promise.all(tokens.map((t) => sendOne(deps, alert, t)));
  const invalid = tokens.filter((_, i) => outcomes[i] === "invalid_token");
  if (invalid.length) await deps.deleteTokens(invalid);

  result.sent = outcomes.filter((o) => o === "sent").length;
  result.removed = invalid.length;
  result.failed = outcomes.filter((o) => o === "failed").length;
  // 한 명에게라도 보냈으면 처리 기록을 남긴다 (I3 제안 5절의 notified_guardian, member_id 없음).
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
  const alertId = parseAlertId(body);
  if (!alertId) return reply(400, { error: "alert_id" });

  try {
    const alert = await deps.loadAlert(alertId);
    if (!alert) return reply(404, { error: "alert_not_found" });
    return reply(200, await pushAlert(deps, alert));
  } catch (e) {
    const message = (e as Error).message === "fcm_config" ? "fcm_config" : "internal";
    console.error("push failed", alertId, message);
    return reply(500, { error: message });
  }
}

// B6 push 함수 단위 시험 (알림 푸시와 방문 결과 푸시). FCM·DB는 흉내 낸다 (네트워크, 비밀값 없이 돈다).
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/push-test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  type Alert,
  ANDROID_CHANNEL_ID,
  bearerMatches,
  buildMessage,
  buildVisitResultMessage,
  classifyFcmError,
  handle,
  parseAlertId,
  parseServiceAccount,
  parseVisitResultAlertId,
  type PushDeps,
  SEND_BUDGET_MS,
  type VisitResult,
} from "../push/push.ts";

const ALERT: Alert = {
  id: "20000000-0000-0000-0000-0000000006a1",
  household_id: "10000000-0000-0000-0000-0000000006aa",
  alias: "상계동 A",
  kind: "emergency",
  stage: "agency",
  state: "open",
  test_mode: false,
  created_at: "2026-12-17T01:00:05+00:00",
  occurred_at: "2026-12-17T01:00:00+00:00",
};
// 방문 결과를 넣으면 알림은 닫힌다. 그래도 결과 푸시는 보낸다.
const VISIT: VisitResult = {
  alert: { ...ALERT, state: "closed" },
  reason: "hospital",
  visited_at: "2026-12-17T02:30:00+00:00",
  notify_guardian: true,
};
const SECRET = "test-webhook-secret";

type Call = { url: string; token: string; body: ReturnType<typeof buildMessage>; auth: string };

function fakeDeps(opts: {
  alert?: Alert | null;
  visit?: VisitResult | null;
  tokens?: string[];
  // 토큰별로 차례로 돌려줄 응답. 없으면 200. Error면 요청이 그 오류로 끝난다 (시간 초과 등)
  responses?: Record<string, (Response | Error)[]>;
  fcm?: boolean;
}) {
  const calls: Call[] = [];
  const deleted: string[][] = [];
  const actions: [string, string][] = [];
  const sleeps: number[] = [];
  const claims: string[] = [];
  const queues = opts.responses ?? {};
  // alert_push_deliveries 흉내. 규칙(누구에게 다시 보내나, 확인·1시간)은 b6_push.test.sql이 실제 DB로 본다.
  const claimedUntil = new Map<string, number>();
  const delivered: string[] = [];
  const clock = { ms: 0 };
  const deps: PushDeps = {
    loadAlert: (id) => Promise.resolve(opts.alert === undefined ? { ...ALERT, id } : opts.alert),
    loadVisitResult: () => Promise.resolve(opts.visit === undefined ? VISIT : opts.visit),
    // visit_result_pushes 흉내: 알림 ID가 이미 있으면 자리를 잡지 못한다.
    claimVisitResultPush: (id) => {
      if (claims.includes(id)) return Promise.resolve(false);
      claims.push(id);
      return Promise.resolve(true);
    },
    releaseVisitResultPush: (id) => {
      claims.splice(claims.indexOf(id), 1);
      return Promise.resolve();
    },
    loadGuardianTokens: () => Promise.resolve(opts.tokens ?? []),
    claimAlertPush: () => {
      const free = [...new Set(opts.tokens ?? [])].filter((t) =>
        !delivered.includes(t) && (claimedUntil.get(t) ?? 0) <= clock.ms
      );
      for (const t of free) claimedUntil.set(t, clock.ms + 50_000);
      return Promise.resolve(free);
    },
    markAlertPushSent: (id, token) => {
      if (delivered.length === 0) actions.push([id, "notified_guardian"]);
      delivered.push(token);
      return Promise.resolve();
    },
    deleteTokens: (t) => {
      deleted.push(t);
      return Promise.resolve();
    },
    recordAction: (id, type) => {
      actions.push([id, type]);
      return Promise.resolve();
    },
    fcm: opts.fcm === false ? null : { projectId: "anbu-test", accessToken: () => Promise.resolve("access-1") },
    fetch: (input, init) => {
      const body = JSON.parse(String(init?.body));
      const token = body.message.token as string;
      calls.push({ url: String(input), token, body, auth: new Headers(init?.headers).get("Authorization") ?? "" });
      assert(init?.signal, "FCM 요청에는 시간 제한이 있다");
      const next = queues[token]?.shift() ?? new Response("{}", { status: 200 });
      return next instanceof Error ? Promise.reject(next) : Promise.resolve(next);
    },
    sleep: (ms) => {
      sleeps.push(ms);
      return Promise.resolve();
    },
    now: () => clock.ms,
  };
  // 비상 버튼을 다시 눌러 새 차례가 시작된 것으로 한다 (alert_pushes.repeated_at 흉내). 때와 간격은 b6_push_repeat.test.sql이 본다.
  const repeat = () => {
    delivered.length = 0;
  };
  return { deps, calls, deleted, actions, sleeps, claims, delivered, clock, repeat };
}

const fcmError = (status: number, code: string, field?: string, headers?: HeadersInit) =>
  new Response(
    JSON.stringify({
      error: {
        code: status,
        status: code === "UNREGISTERED" ? "NOT_FOUND" : code,
        details: [
          { "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: code },
          ...(field ? [{ "@type": "type.googleapis.com/google.rpc.BadRequest", fieldViolations: [{ field }] }] : []),
        ],
      },
    }),
    { status, headers },
  );

const webhook = (id: string, secret = SECRET, method = "POST", type = "INSERT") =>
  new Request("http://localhost/functions/v1/push", {
    method,
    headers: { Authorization: `Bearer ${secret}`, "Content-Type": "application/json" },
    body: method === "POST" ? JSON.stringify({ type, table: "alerts", schema: "public", record: { id } }) : undefined,
  });
// 예약 작업(private.retry_alert_pushes)의 다시 보내기와, 비상 버튼을 다시 눌렀을 때(private.request_repeated_emergency_push)의 요청
const retryWebhook = (id: string) => webhook(id, SECRET, "POST", "RETRY");

Deno.test("메시지: 제목·본문·data·Android 우선순위와 채널", () => {
  const m = buildMessage(ALERT, "tok-1").message;
  assertEquals(m.token, "tok-1");
  assertEquals(m.notification.title, "비상 버튼");
  assert(m.notification.body.includes("상계동 A"));
  assertEquals(m.data, {
    type: "alert",
    alert_id: ALERT.id,
    household_id: ALERT.household_id,
    kind: "emergency",
    stage: "agency",
    test_mode: "false",
    created_at: ALERT.created_at,
    occurred_at: ALERT.occurred_at!,
  });
  assertEquals(m.android, { priority: "high", notification: { channel_id: ANDROID_CHANNEL_ID } });
});

Deno.test("메시지: 시험 알림은 [시험]을 붙이고, 발생 시각이 없으면 data에서 뺀다", () => {
  const m = buildMessage({ ...ALERT, kind: "no_response", stage: "guardian", test_mode: true, occurred_at: null }, "t")
    .message;
  assertEquals(m.notification.title, "[시험] 응답 없음");
  assertEquals(m.data.test_mode, "true");
  assertEquals("occurred_at" in m.data, false);
  for (const v of Object.values(m.data)) assertEquals(typeof v, "string");
});

Deno.test("메시지: 알림 종류마다 제목이 있고 모르는 종류도 보낸다", () => {
  const titles = ["emergency", "no_response", "temp_high", "temp_low", "offline", "unknown"].map((kind) =>
    buildMessage({ ...ALERT, kind }, "t").message.notification.title
  );
  assertEquals(titles, ["비상 버튼", "응답 없음", "고온 주의", "저온 주의", "연결 끊김", "새 알림"]);
});

Deno.test("호출 확인: Bearer 비밀값이 같아야 한다", () => {
  assert(bearerMatches(`Bearer ${SECRET}`, SECRET));
  assert(!bearerMatches(`Bearer ${SECRET}x`, SECRET));
  assert(!bearerMatches(SECRET, SECRET));
  assert(!bearerMatches(null, SECRET));
  assert(!bearerMatches("Bearer ", ""), "비밀값이 설정되지 않으면 모두 거절한다");
});

Deno.test("본문: 웹훅 모양에서 알림 ID를 꺼낸다", () => {
  assertEquals(parseAlertId({ type: "INSERT", table: "alerts", record: { id: ALERT.id } }), ALERT.id);
  assertEquals(parseAlertId({ type: "RETRY", table: "alerts", record: { id: ALERT.id } }), ALERT.id);
  assertEquals(parseAlertId({ type: "UPDATE", table: "alerts", record: { id: ALERT.id } }), null);
  assertEquals(parseAlertId({ type: "INSERT", table: "records", record: { id: ALERT.id } }), null);
  assertEquals(parseAlertId({ type: "INSERT", table: "alerts", record: { id: "1; drop" } }), null);
  assertEquals(parseAlertId(null), null);
});

Deno.test("서비스 계정: 필요한 세 값이 있을 때만 쓴다", () => {
  assertEquals(
    parseServiceAccount(JSON.stringify({ project_id: "p", client_email: "e", private_key: "k", type: "service_account" })),
    { project_id: "p", client_email: "e", private_key: "k" },
  );
  assertEquals(parseServiceAccount(undefined), null);
  assertEquals(parseServiceAccount("{not json"), null);
  assertEquals(parseServiceAccount(JSON.stringify({ project_id: "p" })), null);
});

Deno.test("FCM 오류 분류", async () => {
  const body = async (r: Response) => await r.json();
  assertEquals(classifyFcmError(404, await body(fcmError(404, "UNREGISTERED"))), "invalid_token");
  assertEquals(classifyFcmError(403, await body(fcmError(403, "SENDER_ID_MISMATCH"))), "invalid_token");
  assertEquals(classifyFcmError(400, await body(fcmError(400, "INVALID_ARGUMENT", "message.token"))), "invalid_token");
  assertEquals(classifyFcmError(400, await body(fcmError(400, "INVALID_ARGUMENT", "message.data"))), "fail");
  assertEquals(classifyFcmError(429, await body(fcmError(429, "QUOTA_EXCEEDED"))), "retry");
  assertEquals(classifyFcmError(503, null), "retry");
  assertEquals(classifyFcmError(401, null), "fail");
});

Deno.test("보내기: 보호자 토큰마다 FCM HTTP v1로 보내고 notified_guardian을 한 번 남긴다", async () => {
  const f = fakeDeps({ tokens: ["tok-1", "tok-2", "tok-1"] });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 2, removed: 0, failed: 0 });
  assertEquals(f.calls.map((c) => c.token).sort(), ["tok-1", "tok-2"]);
  for (const c of f.calls) {
    assertEquals(c.url, "https://fcm.googleapis.com/v1/projects/anbu-test/messages:send");
    assertEquals(c.auth, "Bearer access-1");
  }
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);
  assertEquals(f.deleted, []);
});

Deno.test("보내기: 무효 토큰(UNREGISTERED, 토큰 칸 INVALID_ARGUMENT)은 지우고 나머지는 보낸다", async () => {
  const f = fakeDeps({
    tokens: ["gone", "bad", "ok"],
    responses: { gone: [fcmError(404, "UNREGISTERED")], bad: [fcmError(400, "INVALID_ARGUMENT", "message.token")] },
  });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 1, removed: 2, failed: 0 });
  assertEquals(f.deleted.map((t) => [...t].sort()), [["bad", "gone"]]);
  assertEquals(f.actions.length, 1);
});

Deno.test("보내기: 503·429는 한 번 다시 보내고(Retry-After는 10초까지), 그래도 실패면 failed로 센다", async () => {
  const f = fakeDeps({
    tokens: ["flaky", "down"],
    responses: {
      flaky: [fcmError(503, "UNAVAILABLE")],
      down: [fcmError(429, "QUOTA_EXCEEDED", undefined, { "Retry-After": "120" }), fcmError(429, "QUOTA_EXCEEDED")],
    },
  });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 1, removed: 0, failed: 1 });
  assertEquals(f.calls.length, 4);
  assertEquals(f.sleeps.sort((a, b) => a - b), [1000, 10_000]);
  assertEquals(f.deleted, []);
});

Deno.test("보내기: 모두 실패하면 처리 기록을 남기지 않는다", async () => {
  const f = fakeDeps({ tokens: ["tok-1"], responses: { "tok-1": [fcmError(401, "THIRD_PARTY_AUTH_ERROR")] } });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 0, removed: 0, failed: 1 });
  assertEquals(f.calls.length, 1, "4xx는 다시 보내지 않는다");
  assertEquals(f.actions, []);
});

Deno.test("보내기: 토큰이 없으면 FCM 설정 없이도 200으로 끝낸다", async () => {
  const f = fakeDeps({ tokens: [], fcm: false });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { alert_id: ALERT.id, skipped: "no_tokens", sent: 0, removed: 0, failed: 0 });
  assertEquals(f.calls, []);
  assertEquals(f.actions, []);
});

Deno.test("시험 모드 알림: 보내기로 하면(권장안) [시험]을 붙여 보낸다", async () => {
  const f = fakeDeps({ alert: { ...ALERT, test_mode: true }, tokens: ["tok-1"] });
  f.deps.sendTestModeAlerts = true;
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals((await res.json()).sent, 1);
  assertEquals(f.calls[0].body.message.notification.title, "[시험] 비상 버튼");
  assertEquals(f.calls[0].body.message.data.test_mode, "true");
});

Deno.test("시험 모드 알림: 보내지 않기로 하면 건너뛰고 실제 알림은 보낸다", async () => {
  const off = fakeDeps({ alert: { ...ALERT, test_mode: true }, tokens: ["tok-1"] });
  off.deps.sendTestModeAlerts = false;
  const res = await handle(webhook(ALERT.id), off.deps, SECRET);
  assertEquals((await res.json()).skipped, "test_mode");
  assertEquals(off.calls, []);

  const real = fakeDeps({ tokens: ["tok-1"] });
  real.deps.sendTestModeAlerts = false;
  assertEquals((await (await handle(webhook(ALERT.id), real.deps, SECRET)).json()).sent, 1);
});

Deno.test("보내기: 이미 닫힌 알림은 보내지 않는다", async () => {
  const f = fakeDeps({ alert: { ...ALERT, state: "closed" }, tokens: ["tok-1"] });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals((await res.json()).skipped, "closed");
  assertEquals(f.calls, []);
});

Deno.test("보내기: 토큰은 있는데 FCM 설정이 없으면 500 fcm_config", async () => {
  const f = fakeDeps({ tokens: ["tok-1"], fcm: false });
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(res.status, 500);
  assertEquals(await res.json(), { error: "fcm_config" });
});

Deno.test("요청 거절: 비밀값 틀림 401, GET 405, 본문 오류 400, 없는 알림 404", async () => {
  const f = fakeDeps({ tokens: ["tok-1"] });
  assertEquals((await handle(webhook(ALERT.id, "wrong"), f.deps, SECRET)).status, 401);
  assertEquals((await handle(webhook(ALERT.id, SECRET, "GET"), f.deps, SECRET)).status, 405);
  assertEquals((await handle(webhook("not-a-uuid"), f.deps, SECRET)).status, 400);
  const broken = new Request("http://localhost", { method: "POST", headers: { Authorization: `Bearer ${SECRET}` }, body: "{" });
  assertEquals((await handle(broken, f.deps, SECRET)).status, 400);
  const missing = fakeDeps({ alert: null });
  assertEquals((await handle(webhook(ALERT.id), missing.deps, SECRET)).status, 404);
  assertEquals(f.calls, []);
});

// 알림 푸시 다시 보내기 (B6 문서 2.2절)
Deno.test("다시 보내기: 일부 휴대폰에만 갔으면 못 간 휴대폰에만 보내고, 처리 기록은 한 번만 남긴다", async () => {
  const f = fakeDeps({
    tokens: ["ok", "down"],
    responses: { down: [fcmError(503, "UNAVAILABLE"), fcmError(503, "UNAVAILABLE")] },
  });
  const first = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await first.json(), { alert_id: ALERT.id, sent: 1, removed: 0, failed: 1 });
  assertEquals(f.delivered, ["ok"]);

  f.clock.ms += 60_000;
  const again = await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await again.json(), { alert_id: ALERT.id, sent: 1, removed: 0, failed: 0 });
  assertEquals(f.calls.map((c) => c.token).filter((t) => t === "ok").length, 1);
  assertEquals(f.calls.at(-1)!.body, buildMessage(ALERT, "down"), "메시지 모양은 첫 푸시와 같다");
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);
});

Deno.test("다시 보내기: 시간 초과로 끝난 토큰은 failed로 세고 다음 호출이 보낸다", async () => {
  const timeout = () => new DOMException("timed out", "TimeoutError");
  const f = fakeDeps({ tokens: ["slow"], responses: { slow: [timeout(), timeout()] } });
  const first = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await first.json(), { alert_id: ALERT.id, sent: 0, removed: 0, failed: 1 });
  assertEquals(f.actions, []);
  f.clock.ms += 60_000;
  assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).sent, 1);
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);
});

Deno.test("다시 보내기: 다른 호출이 보내는 중이거나 이미 보낸 휴대폰에는 보내지 않는다", async () => {
  const f = fakeDeps({ tokens: ["tok-1"] });
  const results = await Promise.all([
    handle(webhook(ALERT.id), f.deps, SECRET),
    handle(retryWebhook(ALERT.id), f.deps, SECRET),
  ]);
  const bodies = await Promise.all(results.map((r) => r.json()));
  assertEquals(bodies.map((b) => b.sent).sort(), [0, 1]);
  assertEquals(bodies.find((b) => b.sent === 0).skipped, "nothing_to_send");
  f.clock.ms += 60_000;
  assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).skipped, "nothing_to_send");
  assertEquals(f.calls.length, 1);
});

Deno.test("다시 보내기: 받은 휴대폰은 다른 토큰의 결과를 기다리지 않고 바로 적는다 (함수가 도중에 멈춘 경우)", async () => {
  const f = fakeDeps({ tokens: ["ok", "stuck"], responses: { stuck: [fcmError(503, "UNAVAILABLE")] } });
  let stopped = () => {};
  const waiting = new Promise<void>((resolve) => stopped = resolve);
  // "stuck"이 다시 보내기를 기다리는 동안 함수가 멈춘 것으로 본다 (끝나지 않는 sleep).
  f.deps.sleep = () => {
    stopped();
    return new Promise(() => {});
  };
  handle(webhook(ALERT.id), f.deps, SECRET);
  await waiting;
  await new Promise((resolve) => setTimeout(resolve, 0));
  assertEquals(f.delivered, ["ok"]);

  f.clock.ms += 60_000;
  assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).sent, 1);
  assertEquals(f.calls.map((c) => c.token), ["ok", "stuck", "stuck"]);
});

Deno.test("다시 보내기: 잡아 둔 시간이 끝나기 전에 보내기를 멈춘다", async () => {
  const f = fakeDeps({ tokens: ["tok-1"] });
  f.deps.fcm = {
    projectId: "anbu-test",
    accessToken: () => {
      f.clock.ms += SEND_BUDGET_MS; // 인증이 오래 걸렸다
      return Promise.resolve("access-1");
    },
  };
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 0, removed: 0, failed: 1 });
  assertEquals(f.calls, []);
});

Deno.test("다시 보내기: 보냄을 적지 못하면 두 번 더 시도하고, FCM에는 다시 보내지 않는다", async () => {
  const f = fakeDeps({ tokens: ["tok-1"] });
  const mark = f.deps.markAlertPushSent;
  let failures = 2;
  f.deps.markAlertPushSent = (id, token) => failures-- > 0 ? Promise.reject(new Error("db")) : mark(id, token);
  const res = await handle(webhook(ALERT.id), f.deps, SECRET);
  assertEquals((await res.json()).sent, 1);
  assertEquals(f.delivered, ["tok-1"]);
  assertEquals(f.calls.length, 1);
});

Deno.test("다시 보내기: 확인했거나 닫힌 알림은 보내지 않는다. 첫 푸시는 확인한 알림에도 보낸다", async () => {
  for (const [state, skipped] of [["acknowledged", "acknowledged"], ["visit_requested", "acknowledged"], ["closed", "closed"]]) {
    const f = fakeDeps({ alert: { ...ALERT, state }, tokens: ["tok-1"] });
    assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).skipped, skipped);
    assertEquals(f.calls, []);
  }
  const first = fakeDeps({ alert: { ...ALERT, state: "acknowledged" }, tokens: ["tok-1"] });
  assertEquals((await (await handle(webhook(ALERT.id), first.deps, SECRET)).json()).sent, 1);
});

Deno.test("다시 보내기: 시험 알림은 [시험]을 붙이고, 무효 토큰은 지운다", async () => {
  const f = fakeDeps({
    alert: { ...ALERT, test_mode: true },
    tokens: ["gone", "ok"],
    responses: { gone: [fcmError(404, "UNREGISTERED")] },
  });
  const res = await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 1, removed: 1, failed: 0 });
  assertEquals(f.deleted, [["gone"]]);
  assertEquals(f.calls[1].body.message.notification.title, "[시험] 비상 버튼");
});

// 비상 버튼을 다시 누르면 다시 알리기 (B6 문서 2.3절)
Deno.test("다시 알리기: 이미 받은 휴대폰에도 첫 푸시와 같은 메시지를 다시 보내고, 처리 기록을 차례마다 남긴다", async () => {
  const f = fakeDeps({ tokens: ["tok-1", "tok-2"] });
  await handle(webhook(ALERT.id), f.deps, SECRET);
  f.clock.ms += 60_000;
  const unchanged = await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals((await unchanged.json()).skipped, "nothing_to_send", "다시 누르지 않았으면(간격 안에 누른 것도) 보내지 않는다");

  f.repeat();
  const again = await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await again.json(), { alert_id: ALERT.id, sent: 2, removed: 0, failed: 0 });
  assertEquals(f.calls.slice(2).map((c) => c.body), [buildMessage(ALERT, "tok-1"), buildMessage(ALERT, "tok-2")]);
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"], [ALERT.id, "notified_guardian"]]);

  const overlapped = await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals((await overlapped.json()).skipped, "nothing_to_send", "같은 차례의 겹친 호출은 다시 울리지 않는다");
  assertEquals(f.calls.length, 4);
});

Deno.test("다시 알리기: 일부 휴대폰에만 갔으면 다음 호출은 못 간 휴대폰에만 보낸다", async () => {
  const f = fakeDeps({ tokens: ["ok", "down"] });
  await handle(webhook(ALERT.id), f.deps, SECRET);
  f.clock.ms += 60_000;
  f.repeat();
  const failing = f.deps.fetch;
  f.deps.fetch = async (input, init) => {
    const res = await failing(input, init);
    return JSON.parse(String(init?.body)).message.token === "down" ? fcmError(503, "UNAVAILABLE") : res;
  };
  assertEquals(await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json(), {
    alert_id: ALERT.id,
    sent: 1,
    removed: 0,
    failed: 1,
  });
  f.deps.fetch = failing;
  f.clock.ms += 60_000;
  const before = f.calls.length;
  assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).sent, 1);
  assertEquals(f.calls.slice(before).map((c) => c.token), ["down"]);
});

Deno.test("다시 알리기: 요청이 온 사이 확인·방문 요청·종료된 알림은 보내지 않는다", async () => {
  for (const state of ["acknowledged", "visit_requested", "closed"]) {
    const f = fakeDeps({ tokens: ["tok-1"] });
    await handle(webhook(ALERT.id), f.deps, SECRET);
    f.clock.ms += 60_000;
    f.repeat();
    f.deps.loadAlert = () => Promise.resolve({ ...ALERT, state });
    assertEquals((await (await handle(retryWebhook(ALERT.id), f.deps, SECRET)).json()).sent, 0, state);
    assertEquals(f.calls.length, 1, state);
  }
});

Deno.test("다시 알리기: 시험 알림은 첫 푸시와 같이 [시험]을 붙여 보내고, 보내지 않기로 하면 건너뛴다", async () => {
  const f = fakeDeps({ alert: { ...ALERT, test_mode: true }, tokens: ["tok-1"] });
  await handle(webhook(ALERT.id), f.deps, SECRET);
  f.clock.ms += 60_000;
  f.repeat();
  await handle(retryWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(f.calls.map((c) => c.body.message.notification.title), ["[시험] 비상 버튼", "[시험] 비상 버튼"]);

  f.clock.ms += 60_000;
  f.repeat();
  const off = await handle(retryWebhook(ALERT.id), { ...f.deps, sendTestModeAlerts: false }, SECRET);
  assertEquals((await off.json()).skipped, "test_mode");
  assertEquals(f.calls.length, 2);
});

// 방문 결과 푸시 (I3 9절). 본문은 {type: INSERT·UPDATE, table: visit_results, record: {alert_id}}.
const visitWebhook = (alertId: string, type = "INSERT") =>
  new Request("http://localhost/functions/v1/push", {
    method: "POST",
    headers: { Authorization: `Bearer ${SECRET}`, "Content-Type": "application/json" },
    body: JSON.stringify({ type, table: "visit_results", schema: "public", record: { alert_id: alertId } }),
  });

Deno.test("방문 결과 메시지: 제목·본문·data, 메모는 없고 알림 푸시와 같은 Android 틀", () => {
  const m = buildVisitResultMessage(VISIT, "tok-1").message;
  assertEquals(m.token, "tok-1");
  assertEquals(m.notification, { title: "방문 결과", body: "상계동 A: 담당자가 방문했습니다. 결과: 병원" });
  assertEquals(m.data, {
    type: "visit_result",
    alert_id: ALERT.id,
    household_id: ALERT.household_id,
    reason: "hospital",
    test_mode: "false",
    visited_at: VISIT.visited_at,
  });
  assertEquals(m.android, buildMessage(ALERT, "tok-1").message.android);
});

Deno.test("방문 결과 메시지: 사유마다 본문이 있고, 모르는 사유도 보내며, 시험 알림의 결과는 [시험]을 붙인다", () => {
  const bodies = ["normal", "outing", "hospital", "ems", "device_issue", "false_alarm", "unknown"].map((reason) =>
    buildVisitResultMessage({ ...VISIT, reason }, "t").message.notification.body.replace("상계동 A: ", "")
  );
  assertEquals(bodies, [
    "담당자가 방문했습니다. 결과: 정상",
    "담당자가 방문했습니다. 결과: 외출",
    "담당자가 방문했습니다. 결과: 병원",
    "담당자가 방문했습니다. 결과: 119 이송",
    "담당자가 방문했습니다. 결과: 기기 문제",
    "담당자가 방문했습니다. 결과: 오작동",
    "담당자가 방문 결과를 남겼습니다.",
  ]);
  const test = buildVisitResultMessage({ ...VISIT, alert: { ...ALERT, test_mode: true } }, "t").message;
  assertEquals(test.notification.title, "[시험] 방문 결과");
  assertEquals(test.data.test_mode, "true");
  for (const v of Object.values(test.data)) assertEquals(typeof v, "string");
});

Deno.test("본문: 방문 결과 저장(INSERT·UPDATE)에서 알림 ID를 꺼낸다", () => {
  const record = { alert_id: ALERT.id };
  assertEquals(parseVisitResultAlertId({ type: "INSERT", table: "visit_results", record }), ALERT.id);
  assertEquals(parseVisitResultAlertId({ type: "UPDATE", table: "visit_results", record }), ALERT.id);
  assertEquals(parseVisitResultAlertId({ type: "DELETE", table: "visit_results", record }), null);
  assertEquals(parseVisitResultAlertId({ type: "INSERT", table: "alerts", record }), null);
  assertEquals(parseVisitResultAlertId({ type: "INSERT", table: "visit_results", record: { id: ALERT.id } }), null);
  assertEquals(parseVisitResultAlertId({ type: "INSERT", table: "visit_results", record: { alert_id: "x" } }), null);
  assertEquals(parseAlertId({ type: "INSERT", table: "visit_results", record: { id: ALERT.id } }), null);
});

Deno.test("방문 결과: 닫힌 알림이어도 보호자 토큰마다 보내고, 보낸 기록과 notified_guardian을 남긴다", async () => {
  const f = fakeDeps({ tokens: ["tok-1", "tok-2", "tok-1"] });
  const res = await handle(visitWebhook(ALERT.id, "UPDATE"), f.deps, SECRET);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 2, removed: 0, failed: 0 });
  assertEquals(f.calls.map((c) => c.token).sort(), ["tok-1", "tok-2"]);
  for (const c of f.calls) {
    assertEquals(c.url, "https://fcm.googleapis.com/v1/projects/anbu-test/messages:send");
    assertEquals(c.body.message.notification.title, "방문 결과");
    assertEquals(c.body.message.data.type, "visit_result");
  }
  assertEquals(f.claims, [ALERT.id]);
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);
});

Deno.test("방문 결과: 이미 보낸 결과는 다시 저장해도 보내지 않는다", async () => {
  const f = fakeDeps({ tokens: ["tok-1"] });
  assertEquals((await (await handle(visitWebhook(ALERT.id), f.deps, SECRET)).json()).sent, 1);
  const again = await handle(visitWebhook(ALERT.id, "UPDATE"), f.deps, SECRET);
  assertEquals(await again.json(), { alert_id: ALERT.id, skipped: "already_sent", sent: 0, removed: 0, failed: 0 });
  assertEquals(f.calls.length, 1);
  assertEquals(f.actions.length, 1);
});

Deno.test("방문 결과: 보호자에게 알림이 꺼져 있으면 보내지 않고 자리도 잡지 않는다", async () => {
  const f = fakeDeps({ visit: { ...VISIT, notify_guardian: false }, tokens: ["tok-1"] });
  const res = await handle(visitWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, skipped: "not_requested", sent: 0, removed: 0, failed: 0 });
  assertEquals(f.calls, []);
  assertEquals(f.claims, []);
});

Deno.test("방문 결과: 한 명에게도 못 보냈으면 보낸 기록을 지워 다시 저장할 때 다시 보낸다", async () => {
  const f = fakeDeps({
    tokens: ["gone", "bad"],
    responses: { gone: [fcmError(404, "UNREGISTERED")], bad: [fcmError(401, "THIRD_PARTY_AUTH_ERROR")] },
  });
  const res = await handle(visitWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 0, removed: 1, failed: 1 });
  assertEquals(f.deleted, [["gone"]]);
  assertEquals(f.claims, [], "자리를 지운다");
  assertEquals(f.actions, []);

  // 다시 저장하면 (남은 토큰이 이번에는 된다) 그때 보낸다
  const retry = await handle(visitWebhook(ALERT.id, "UPDATE"), f.deps, SECRET);
  assertEquals((await retry.json()).sent, 2);
  assertEquals(f.claims, [ALERT.id]);
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);
});

Deno.test("방문 결과: 일부 토큰만 성공해도 보낸 기록을 남기고 다시 보내지 않는다", async () => {
  const f = fakeDeps({ tokens: ["ok", "bad"], responses: { bad: [fcmError(401, "THIRD_PARTY_AUTH_ERROR")] } });
  const res = await handle(visitWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, sent: 1, removed: 0, failed: 1 });
  assertEquals(f.claims, [ALERT.id], "자리를 지우지 않는다");
  assertEquals(f.actions, [[ALERT.id, "notified_guardian"]]);

  const again = await handle(visitWebhook(ALERT.id, "UPDATE"), f.deps, SECRET);
  assertEquals((await again.json()).skipped, "already_sent");
  assertEquals(f.calls.length, 2);
});

Deno.test("방문 결과: 토큰이 없으면 FCM 설정 없이 200으로 끝내고, 토큰이 있는데 설정이 없으면 500", async () => {
  const none = fakeDeps({ tokens: [], fcm: false });
  const res = await handle(visitWebhook(ALERT.id), none.deps, SECRET);
  assertEquals(await res.json(), { alert_id: ALERT.id, skipped: "no_tokens", sent: 0, removed: 0, failed: 0 });
  assertEquals(none.claims, []);

  const noFcm = fakeDeps({ tokens: ["tok-1"], fcm: false });
  const failed = await handle(visitWebhook(ALERT.id), noFcm.deps, SECRET);
  assertEquals(failed.status, 500);
  assertEquals(await failed.json(), { error: "fcm_config" });
  assertEquals(noFcm.claims, [], "보내지 못했으면 자리를 잡지 않는다");
});

Deno.test("방문 결과: 시험 알림의 결과는 [시험]을 붙여 보내고, 보내지 않기로 하면 건너뛴다", async () => {
  const visit = { ...VISIT, alert: { ...ALERT, test_mode: true } };
  const on = fakeDeps({ visit, tokens: ["tok-1"] });
  on.deps.sendTestModeAlerts = true;
  assertEquals((await (await handle(visitWebhook(ALERT.id), on.deps, SECRET)).json()).sent, 1);
  assertEquals(on.calls[0].body.message.notification.title, "[시험] 방문 결과");

  const off = fakeDeps({ visit, tokens: ["tok-1"] });
  off.deps.sendTestModeAlerts = false;
  assertEquals((await (await handle(visitWebhook(ALERT.id), off.deps, SECRET)).json()).skipped, "test_mode");
  assertEquals(off.calls, []);
  assertEquals(off.claims, []);
});

Deno.test("방문 결과: 없는 결과는 404", async () => {
  const f = fakeDeps({ visit: null, tokens: ["tok-1"] });
  const res = await handle(visitWebhook(ALERT.id), f.deps, SECRET);
  assertEquals(res.status, 404);
  assertEquals(await res.json(), { error: "visit_result_not_found" });
  assertEquals(f.calls, []);
});

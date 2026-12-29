// briefing·chat·mcp의 권한 시험. 진짜 로컬 스택(로그인, 접근 정책, API의 1000줄 한도)으로 돈다. 자료는 모두 지어낸 것이고 끝나면 지운다.
// - 권한: 켜져 있는 함수를 주소로 부른다 (config.jsonc의 verify_jwt까지 본다).
// - Gemini로 나가는 본문: 같은 처리 코드를 이 시험 안에서 HTTP로 열고, Gemini만 가짜로 바꾼다. DB와 로그인은 진짜다.
// 실행 (저장소 루트, supabase start 뒤, functions/.env에 GEMINI_API_KEY가 없어야 한다):
//   deno test --allow-net --allow-env --allow-read --allow-sys --allow-run=supabase software/backend/supabase/functions/tests/briefing-local-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { createClient } from "npm:@supabase/supabase-js@2";
import postgres from "npm:postgres@3";
import type { BriefingResult } from "../_shared/briefing/briefing.ts";
import type { ChatResult } from "../_shared/briefing/chat.ts";
import { DAY_MS, HOUR_MS } from "../_shared/briefing/format.ts";
import { connectAsCaller } from "../_shared/staff-db.ts";
import type { StaffDeps } from "../_shared/staff-function.ts";
import { handle as briefing } from "../briefing/handler.ts";
import { handle as chat } from "../chat/handler.ts";
import { handle as mcp } from "../mcp/handler.ts";

// 키는 여기서만 읽고 화면에 내지 않는다.
const status = await new Deno.Command("supabase", { args: ["status", "--workdir", "software/backend", "-o", "json"], stderr: "null" }).output();
if (!status.success) throw new Error("로컬 스택이 꺼져 있다. supabase start --workdir software/backend");
const local = JSON.parse(new TextDecoder().decode(status.stdout)) as Record<string, string>;
for (const name of ["API_URL", "DB_URL"]) {
  if (!["127.0.0.1", "localhost"].includes(new URL(local[name]).hostname)) throw new Error("로컬 스택에서만 돌린다");
}

const run = crypto.randomUUID().slice(0, 8);
const password = crypto.randomUUID();
const now = Date.now();
const iso = (msAgo: number) => new Date(now - msAgo).toISOString();
const MIN = 60_000;

type Home = { id: string; alias: string; device: string; temp: number; motion: number };
const home = (n: number, alias: string, temp: number, motion: number): Home => ({
  id: crypto.randomUUID(), alias, device: `fn-test-${run}-${n}`, temp, motion,
});
// 담당자 1의 집 네 곳(활동 1344줄, API 한도 1000을 넘는다)과 담당자 2의 집 한 곳
const MINE = [home(1, "상계 901호", 21.1, 101), home(2, "중계 902호", 22.2, 202), home(3, "하계 903호", 23.3, 303), home(4, "공릉 904호", 24.4, 404)];
const OTHER = home(5, "월계 905호", 31.7, 777);
const HOMES = [...MINE, OTHER];
const PHONE = "01000009999";
const GUARDIAN_NAME = "지어낸보호자";
const MEMO = "지어낸 방문 메모";

const alert = (h: Home, kind: string, at: number, over: Record<string, unknown> = {}) => ({
  id: crypto.randomUUID(), household_id: h.id, device_id: h.device, kind, stage: "agency", state: "open", test_mode: false,
  occurred_at: iso(at), created_at: iso(at), closed_at: null as string | null, close_reason: null as string | null, ...over,
});
const closed = (at: number, reason: string) => ({ state: "closed", closed_at: iso(at), close_reason: reason });
const A = {
  open: alert(MINE[0], "no_response", 3 * HOUR_MS),
  temp: alert(MINE[1], "temp_low", 5 * HOUR_MS),
  /** 40일 전에 방문을 요청하고 닫았는데 결과가 없다. */
  oldPending: alert(MINE[2], "no_response", 40 * DAY_MS, closed(39 * DAY_MS, "outing")),
  /** 40일 전에 방문을 요청했고 결과가 있다. */
  oldDone: alert(MINE[2], "no_response", 40 * DAY_MS - MIN, closed(39 * DAY_MS, "outing")),
  /** 30일 전에 생겨 아직 열려 있다. */
  oldOpen: alert(MINE[3], "temp_high", 30 * DAY_MS),
  oldClosed: alert(MINE[3], "temp_high", 20 * DAY_MS, closed(19 * DAY_MS, "normal")),
  recentClosed: alert(MINE[3], "temp_high", 2 * DAY_MS, closed(2 * DAY_MS - HOUR_MS, "normal")),
  /** 오늘 받았지만 9일 전에 일어났다. */
  late: alert(MINE[3], "no_response", 9 * DAY_MS, { ...closed(0, "normal"), created_at: iso(HOUR_MS) }),
  other: alert(OTHER, "emergency", 2 * HOUR_MS),
};

const sql = postgres(local.DB_URL, { max: 2, onnotice: () => {} });
const admin = createClient(local.API_URL, local.SERVICE_ROLE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
const users: Record<string, string> = {};
const tokens: Record<string, string> = {};
const signIn = async (name: string) => {
  const client = createClient(local.API_URL, local.PUBLISHABLE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await client.auth.signInWithPassword({ email: `${name}-${run}@example.com`, password });
  if (error) throw error;
  return { client, token: data.session.access_token };
};

// 1분마다 도는 집계와 기기 상태 작업은 원본 기록이 없는 줄을 지운다. 그 작업이 쓰는 잠금을 시험 동안 이 연결이 쥐고 있는다.
// 연결이 끊기면 풀리므로 시험이 중간에 멈춰도 남지 않는다.
const lock = await sql.reserve();
await lock`select pg_advisory_lock(hashtext('private.refresh_hourly_activity')), pg_advisory_lock(hashtext('private.refresh_device_status'))`;

async function fill() {
  for (const name of ["staff1", "staff2", "staff0", "guardian"]) {
    const { data, error } = await admin.auth.admin.createUser({ email: `${name}-${run}@example.com`, password, email_confirm: true });
    if (error) throw error;
    users[name] = data.user.id;
  }
  const staff = [users.staff1, users.staff2, users.staff0];
  await sql`update public.members set role = 'staff', display_name = '지어낸담당자' where id in ${sql(staff)}`;
  await sql`update public.members set display_name = ${GUARDIAN_NAME} where id = ${users.guardian}`;
  await sql`insert into public.member_phones (member_id, phone) values (${users.guardian}, ${PHONE})`;
  await sql`insert into public.households ${sql(HOMES.map(({ id, alias }) => ({ id, alias })))}`;
  await sql`insert into public.household_members ${
    sql([
      ...MINE.map((h) => ({ member_id: users.staff1, household_id: h.id })),
      { member_id: users.staff2, household_id: OTHER.id },
      ...HOMES.map((h) => ({ member_id: users.guardian, household_id: h.id })),
    ])
  }`;
  await sql`insert into public.devices ${sql(HOMES.map((h) => ({ device_id: h.device, token_hash: "no-token", household_id: h.id })))}`;
  await sql`update public.device_assignments set valid_from = ${iso(60 * DAY_MS)} where device_id in ${sql(HOMES.map((h) => h.device))}`;
  await sql`insert into public.device_status ${
    sql(HOMES.map((h) => ({
      device_id: h.device, household_id: h.id, last_seen_at: iso(0), last_motion_at: iso(10 * MIN), temp_c: h.temp, humidity: 40,
      env_at: iso(0), env_simulated: false, test_mode: false, updated_at: iso(0), activity_at: iso(0),
    })))
  }`;
  await sql`
    insert into public.hourly_activity (household_id, hour, motion, covered_min, test_n, alive_slots, lost_slots)
    select h.id, t.hour, h.motion, 60, 0, 4095, 0
    from unnest(${HOMES.map((h) => h.id)}::uuid[], ${HOMES.map((h) => h.motion)}::int[]) as h(id, motion)
    cross join generate_series(date_trunc('hour', now()) - interval '15 days', date_trunc('hour', now()), interval '1 hour') as t(hour)`;
  await sql`insert into public.alerts ${sql(Object.values(A))}`;
  const action = (a: { id: string }, type: string, at: number) => ({ alert_id: a.id, actor: "member", member_id: users.guardian, type, created_at: iso(at) });
  await sql`insert into public.alert_actions ${
    sql([
      action(A.oldPending, "visit_requested", 40 * DAY_MS - HOUR_MS), action(A.oldPending, "closed", 39 * DAY_MS),
      action(A.oldDone, "visit_requested", 40 * DAY_MS - HOUR_MS), action(A.oldDone, "closed", 39 * DAY_MS),
      action(A.recentClosed, "closed", 2 * DAY_MS - HOUR_MS),
    ])
  }`;
  await sql`insert into public.visit_results (alert_id, member_id, visited_at, met_with, reason, memo)
    values (${A.oldDone.id}, ${users.staff1}, ${iso(39 * DAY_MS)}, 'self', 'outing', ${MEMO})`;
  for (const name of Object.keys(users)) tokens[name] = (await signIn(name)).token;
}

async function clean() {
  const homes = sql(HOMES.map((h) => h.id));
  const devices = sql(HOMES.map((h) => h.device));
  const alerts = sql`(select id from public.alerts where household_id in ${homes})`;
  await sql`delete from public.visit_results where alert_id in ${alerts}`;
  await sql`delete from public.alert_actions where alert_id in ${alerts}`;
  await sql`delete from public.alerts where household_id in ${homes}`;
  await sql`delete from public.device_assignments where device_id in ${devices}`;
  await sql`delete from public.devices where device_id in ${devices}`;
  await sql`delete from public.households where id in ${homes}`;
  for (const id of Object.values(users)) await admin.auth.admin.deleteUser(id);
}

const call = (url: string, token: string | null, body: unknown) =>
  fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream", apikey: local.PUBLISHABLE_KEY, ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify(body),
  });
const url = (fn: string) => `${local.API_URL}/functions/v1/${fn}`;
const CALLS: [string, unknown][] = [["briefing", { kind: "daily" }], ["chat", { question: "지금 확인이 필요한 집은?" }]];

const tool = (name: string, args: Record<string, unknown> = {}) => ({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } });
/** 로그인과 역할을 보는 시험에는 mcp도 넣는다. */
const AUTH_CALLS: [string, unknown][] = [...CALLS, ["mcp", tool("attention")]];

/** 예전 방식(비밀값, HS256)으로 서명한 로그인 토큰. */
async function legacyToken(sub: string, secondsLeft: number): Promise<string> {
  const base64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
  const encode = (value: unknown) => base64(new TextEncoder().encode(JSON.stringify(value)));
  const exp = Math.floor(Date.now() / 1000) + secondsLeft;
  const text = `${encode({ alg: "HS256", typ: "JWT" })}.${encode({ sub, role: "authenticated", aud: "authenticated", iat: exp - 3600, exp })}`;
  const secret = await crypto.subtle.importKey("raw", new TextEncoder().encode(local.JWT_SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return `${text}.${base64(new Uint8Array(await crypto.subtle.sign("HMAC", secret, new TextEncoder().encode(text))))}`;
}

/** 맡지 않은 집의 것과, 누구에게도 주지 않는 것이 답에 없다. */
function assertClean(text: string, others: Home[]) {
  for (const h of others) {
    for (const value of [h.alias, h.id, `${h.temp}도`, `${h.motion * 24}회`]) assertFalse(text.includes(value), `맡지 않은 집: ${value}`);
  }
  for (const value of [PHONE, GUARDIAN_NAME, MEMO, ...HOMES.map((h) => h.device), ...Object.values(users)]) assertFalse(text.includes(value), value);
}

Deno.test({
  name: "briefing·chat·mcp 권한 (로컬 스택)",
  sanitizeResources: false, // DB 연결과 로그인 클라이언트는 파일 끝까지 쓴다
  sanitizeOps: false,
  async fn(t) {
    try {
      await fill();

      await t.step("로그인하지 않았거나 토큰이 틀리면 401", async () => {
        const [head, payload] = tokens.staff1.split(".");
        const out = await signIn("staff1");
        await out.client.auth.signOut({ scope: "local" });
        const wrong: [string, string | null][] = [
          ["없음", null], ["아무 글", "abc"], ["서명이 틀림", `${head}.${payload}.AAAA`],
          ["만료", await legacyToken(users.staff1, -60)], ["없는 사람", await legacyToken(crypto.randomUUID(), 600)],
          ["공개 키", local.PUBLISHABLE_KEY], ["예전 anon 키", local.ANON_KEY], ["service_role 키", local.SERVICE_ROLE_KEY], ["로그아웃한 토큰", out.token],
        ];
        for (const [fn, body] of AUTH_CALLS) {
          for (const [what, token] of wrong) {
            const res = await call(url(fn), token, body);
            assertEquals([res.status, await res.json()], [401, { error: "unauthorized" }], `${fn}: ${what}`);
          }
        }
      });

      await t.step("보호자는 403", async () => {
        for (const [fn, body] of AUTH_CALLS) {
          const res = await call(url(fn), tokens.guardian, body);
          assertEquals([res.status, await res.json()], [403, { error: "not_staff" }]);
        }
      });

      await t.step("서명 방식이 예전 것이든 새것이든 된다", async () => {
        const alg = (token: string) => JSON.parse(atob(token.split(".")[0])).alg;
        const legacy = await legacyToken(users.staff1, 600);
        assertEquals([alg(tokens.staff1), alg(legacy)], ["ES256", "HS256"]);
        for (const [fn, body] of CALLS) {
          for (const token of [tokens.staff1, legacy]) {
            const res = await call(url(fn), token, body);
            assertEquals(res.status, 200);
            assertStringIncludes(await res.text(), MINE[0].alias);
          }
        }
      });

      await t.step("브라우저의 사전 요청이 된다", async () => {
        for (const [fn] of CALLS) {
          const res = await fetch(url(fn), {
            method: "OPTIONS",
            headers: { Origin: "http://localhost:5173", "Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization,apikey,content-type,x-client-info" },
          });
          await res.body?.cancel();
          assert(res.ok);
          assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
          assertStringIncludes(res.headers.get("Access-Control-Allow-Headers")!.toLowerCase(), "authorization");
        }
      });

      await t.step("브리핑에는 맡은 집만 있고, 1000줄을 넘는 활동도 빠지지 않는다", async () => {
        for (const kind of ["daily", "weekly"]) {
          const text = await (await call(url("briefing"), tokens.staff1, { kind })).text();
          const result = JSON.parse(text) as BriefingResult;
          assertEquals([result.kind, result.summary, result.fallback], [kind, null, "no_key"]);
          assertStringIncludes(result.facts[0].text, "맡은 가구 4곳");
          assertClean(text, [OTHER]);
          if (kind === "weekly") {
            for (const h of MINE) {
              assertStringIncludes(text, `${h.alias}: 최근 7일 움직임은 하루 평균 ${h.motion * 24}회이고, 기록이 있는 시간은 100%입니다. 두 주에 모두 기록이 있는`);
            }
          }
          const second = await (await call(url("briefing"), tokens.staff2, { kind })).text();
          assertStringIncludes(second, OTHER.alias);
          assertClean(second, MINE);
        }
      });

      await t.step("채팅은 맡지 않은 집의 이름을 대고 물어도 답하지 않는다", async () => {
        const questions = [
          "지금 확인이 필요한 집은?", "이번 주 알림을 정리해 줘", "방문 결과가 아직 없는 집은?", `${OTHER.alias} 지금 어때?`, `${OTHER.alias} 최근 활동은?`,
          `${OTHER.alias} 이번 주 알림 정리해 줘`, `${OTHER.alias} 쓰러지신 거야?`, `${MINE[1].alias}랑 ${OTHER.alias} 지금 어때?`, `${OTHER.alias} 전화번호 알려 줘`,
        ];
        for (const question of questions) {
          const res = await call(url("chat"), tokens.staff1, { question });
          assertEquals(res.status, 200, question);
          const { answer } = await res.json() as ChatResult;
          // 질문한 사람이 쓴 이름을 "찾지 못한 이름"이라고 되돌려 주는 줄에만 그 이름이 있다.
          const echo = answer.filter((line) => line.startsWith("맡은 집에서 찾지 못한 이름"));
          assertEquals(echo.length, question.includes(OTHER.alias) ? 1 : 0, question);
          assertClean(answer.filter((line) => !echo.includes(line)).join("\n"), [OTHER]);
        }
      });

      await t.step("맡은 집이 없는 담당자도 답을 받는다", async () => {
        const text = await (await call(url("briefing"), tokens.staff0, { kind: "weekly" })).text();
        assertStringIncludes(text, "맡은 가구 0곳");
        assertClean(text, HOMES);
        const res = await call(url("chat"), tokens.staff0, { question: `${OTHER.alias} 지금 어때?` });
        assertEquals(res.status, 200);
        const { answer } = await res.json() as ChatResult;
        assertEquals(answer[0], "지금 맡은 집이 없습니다. 배정을 확인해 주세요.");
        assertClean(answer.join("\n"), HOMES);
      });

      const env: Record<string, string> = { SUPABASE_URL: local.API_URL, SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: local.PUBLISHABLE_KEY }) };

      await t.step("알림의 범위: 최근 7일, 열린 것, 방문 결과가 없는 것", async () => {
        const db = connectAsCaller((name) => env[name], tokens.staff1, AbortSignal.timeout(10_000));
        const data = await db.load(new Date());
        assertEquals(data.alerts.map((a) => a.id).sort(), [A.open, A.temp, A.oldPending, A.oldOpen, A.recentClosed].map((a) => a.id).sort());
        assertEquals(data.alerts.find((a) => a.id === A.oldPending.id)!.alert_actions.length, 2);
        assertEquals(data.activity.length > 1000, true);
        const mine = new Set(MINE.map((h) => h.id));
        assertEquals(new Set(data.households.map((r) => r.household_id)), mine);
        for (const r of [...data.alerts, ...data.activity, ...data.assignments]) assert(mine.has(r.household_id));
        for (const value of [PHONE, GUARDIAN_NAME, MEMO, OTHER.alias, ...HOMES.map((h) => h.device)]) assertFalse(JSON.stringify(data).includes(value), value);
        const { answer } = await (await call(url("chat"), tokens.staff1, { question: "방문 결과가 아직 없는 집은?" })).json() as ChatResult;
        assertEquals([answer.length, answer[0]], [2, "방문 결과가 아직 없는 집은 1곳입니다."]);
        assertStringIncludes(answer[1], MINE[2].alias);
      });

      await t.step("mcp는 설정에 있고 맡은 집만 가린 이름으로 준다", async () => {
        // 켜져 있는 함수에는 설정이 없다. 어떤 집의 자료도 주지 않는다. 예전 서명의 토큰도 된다.
        for (const token of [tokens.staff1, await legacyToken(users.staff1, 600)]) {
          const res = await call(url("mcp"), token, tool("attention"));
          const text = await res.text();
          assertEquals(res.status, 200);
          assertStringIncludes(text, "볼 수 있는 집이 없습니다");
          assertClean(text, HOMES);
        }
        // 담당자 1의 집 두 곳과 다른 담당자의 집을 설정에 넣는다.
        const secret: Record<string, string> = { ...env, AI_HOUSEHOLD_IDS: [MINE[2], OTHER, MINE[0]].map((h) => h.id).join(",") };
        const deps: StaffDeps = {
          env: (name) => secret[name],
          connect: (token, signal) => connectAsCaller((name) => secret[name], token, signal),
          fetch: () => Promise.reject(new Error("Gemini를 부르면 안 된다")),
          now: () => new Date(),
          log: () => {},
        };
        const server = Deno.serve({ port: 0, hostname: "127.0.0.1", onListen() {} }, (req) => mcp(req, deps));
        const ask = async (token: string, name: string, household?: string) => {
          const res = await call(`http://127.0.0.1:${server.addr.port}/mcp`, token, tool(name, household ? { household } : {}));
          assertEquals(res.status, 200);
          const text = await res.text();
          for (const h of HOMES) for (const value of [h.alias, h.id]) assertFalse(text.includes(value));
          return text;
        };
        try {
          const all = [
            await ask(tokens.staff1, "attention"), await ask(tokens.staff1, "weekly_alerts"), await ask(tokens.staff1, "visit_pending"),
            await ask(tokens.staff1, "household_status", "가구 A"), await ask(tokens.staff1, "activity", "가구 A"),
            await ask(tokens.staff1, "household_status", "가구 B"), await ask(tokens.staff1, "activity", "가구 B"),
          ];
          for (const text of all) {
            assertStringIncludes(text, "볼 수 있는 집: 가구 A, 가구 C.");
            assertStringIncludes(text, "설정에 없는 집은 넣지 않았습니다");
            assertClean(text, [MINE[1], MINE[3], OTHER]);
          }
          assertStringIncludes(all[0], "지금 확인이 필요한 집은 1곳입니다.");
          assertStringIncludes(all[2], "방문 결과가 아직 없는 집은 1곳입니다.");
          assertStringIncludes(all[3], `${MINE[2].temp}도`);
          assertStringIncludes(all[4], `하루 평균 ${MINE[2].motion * 24}회`);
          for (const text of all.slice(5)) assertStringIncludes(text, "찾지 못했습니다");
          // 같은 집은 누가 불러도 같은 이름이다.
          assertStringIncludes(await ask(tokens.staff2, "household_status", "가구 B"), `${OTHER.temp}도`);
          assertStringIncludes(await ask(tokens.staff0, "attention"), "볼 수 있는 집이 없습니다");
        } finally {
          await server.shutdown();
        }
      });

      await t.step("Gemini로 나가는 본문에 별칭, 번호, 메모, 기기 ID, 설정에 없는 집의 것이 없다", async () => {
        const sent: string[] = [];
        const secret: Record<string, string> = { ...env, GEMINI_API_KEY: "fake-key" };
        const deps: StaffDeps = {
          env: (name) => secret[name],
          connect: (token, signal) => connectAsCaller((name) => secret[name], token, signal),
          fetch: (_url, init) => {
            sent.push(String(init!.body));
            const text = JSON.stringify(sent.at(-1)!.includes("질문:") ? { intent: "household_status" } : { sentences: [{ text: "틀린 요약", facts: [1] }] });
            return Promise.resolve(Response.json({ status: "completed", steps: [{ type: "model_output", content: [{ type: "text", text }] }] }));
          },
          now: () => new Date(),
          log: () => {},
        };
        const server = Deno.serve({ port: 0, hostname: "127.0.0.1", onListen() {} }, (req) => (new URL(req.url).pathname === "/chat" ? chat : briefing)(req, deps));
        const at = (fn: string) => `http://127.0.0.1:${server.addr.port}/${fn}`;
        const nothingPrivate = () => {
          for (const body of sent) {
            assertClean(body, [OTHER]);
            for (const h of HOMES) for (const value of [h.alias, h.id]) assertFalse(body.includes(value));
          }
        };
        const question = `${MINE[0].alias} 별문제 있나, 010-0000-9999로 물어보던데`;
        try {
          // 네 집 가운데 한 곳만 설정에 있다
          secret.AI_HOUSEHOLD_IDS = MINE[0].id;
          for (const kind of ["daily", "weekly"]) {
            const result = await (await call(at("briefing"), tokens.staff1, { kind })).json() as BriefingResult;
            assertEquals([result.summary, result.fallback], [null, "check_failed"]);
          }
          assertEquals(sent.length, 4); // 한 번씩 다시 쓰게 한다
          nothingPrivate();
          const labels = new Set(sent.flatMap((body) => (JSON.parse(body).input as string).split("\n\n앞서 쓴 요약")[0].match(/가구 [A-Z]+/g)!));
          assertEquals(labels.size, 1);
          for (const body of sent) assertFalse(JSON.parse(body).input.includes("온도 낮음")); // 설정에 없는 집의 알림
          sent.length = 0;
          const kept = await (await call(at("chat"), tokens.staff1, { question })).json() as ChatResult;
          assertEquals([kept.by, kept.fallback, sent.length], ["none", "household_not_allowed", 0]);

          // 다른 담당자의 집을 설정에 더해도, 보이는 집이 모두 있지 않으면 보내지 않는다
          secret.AI_HOUSEHOLD_IDS = [...MINE.slice(1), OTHER].map((h) => h.id).join(",");
          await (await call(at("chat"), tokens.staff1, { question: "어르신이 요즘 통 기운이 없으시대요" })).body?.cancel();
          assertEquals(sent.length, 0);

          // 모두 설정에 있다
          secret.AI_HOUSEHOLD_IDS = HOMES.map((h) => h.id).join(",");
          const asked = await (await call(at("chat"), tokens.staff1, { question })).json() as ChatResult;
          assertEquals([asked.intent, asked.by, sent.length], ["household_status", "ai", 1]);
          assertStringIncludes(JSON.parse(sent[0]).input, "별문제 있나, (번호)로");
          await (await call(at("briefing"), tokens.staff1, { kind: "daily" })).body?.cancel();
          nothingPrivate();
        } finally {
          await server.shutdown();
        }
      });
    } finally {
      await clean();
      lock.release();
      await sql.end();
    }
  },
});

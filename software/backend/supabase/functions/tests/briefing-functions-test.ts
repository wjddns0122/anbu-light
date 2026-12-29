// briefing·chat 함수의 입구 시험. 가짜 연결과 가짜 Gemini만 쓴다 (네트워크, 비밀값 없이 돈다).
// 진짜 DB의 권한은 briefing-local-test.ts에서 본다.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/briefing-functions-test.ts
import { assert, assertEquals, assertFalse, assertRejects, assertStringIncludes } from "jsr:@std/assert@1";
import type { BriefingResult } from "../_shared/briefing/briefing.ts";
import { type ChatResult, GUIDE } from "../_shared/briefing/chat.ts";
import { LoadError, readAll } from "../_shared/briefing/load.ts";
import type { BriefingData } from "../_shared/briefing/types.ts";
import type { LogLine, StaffDb, StaffDeps } from "../_shared/staff-function.ts";
import { handle as briefing } from "../briefing/handler.ts";
import { handle as chat } from "../chat/handler.ts";
import { ALL_HOMES, dataOf, idOf, idsOf, NOW, pick } from "./briefing-fixtures.ts";

const DATA = pick(...ALL_HOMES);
const ALL_IDS = [...idsOf(DATA)].join(",");
const TOKEN = "header.payload.signature";
const USER = "00000000-0000-4000-8000-00000000abcd";
const KEY = "test-gemini-key";

type Options = {
  env?: Record<string, string>;
  data?: BriefingData;
  db?: Partial<StaffDb>;
  /** Gemini의 답. 없으면 부르면 안 된다. */
  gemini?: (body: string, signal: AbortSignal) => Promise<Response>;
};
const reply = (value: unknown) =>
  Promise.resolve(Response.json({
    status: "completed",
    steps: [{ type: "model_output", content: [{ type: "text", text: JSON.stringify(value) }] }],
    usage: { total_input_tokens: 11, total_output_tokens: 7, total_thought_tokens: 0 },
  }));

function setup({ env = {}, data = DATA, db = {}, gemini }: Options = {}) {
  const logs: LogLine[] = [];
  const sent: string[] = [];
  const reads: string[] = [];
  const deps: StaffDeps = {
    env: (name) => env[name],
    connect: () => ({
      userId: () => Promise.resolve(USER),
      role: () => Promise.resolve("staff"),
      load: () => {
        reads.push("load");
        return Promise.resolve(structuredClone(data));
      },
      ...db,
    }),
    fetch: (_url, init) => {
      sent.push(String(init!.body));
      if (!gemini) throw new Error("Gemini를 부르면 안 된다");
      return gemini(String(init!.body), init!.signal!);
    },
    now: () => NOW,
    log: (line) => logs.push(line),
  };
  return { deps, logs, sent, reads };
}
const post = (body: unknown, token: string | null = TOKEN) =>
  new Request("http://localhost/", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
const both = [
  { name: "briefing", handle: briefing, body: { kind: "daily" } },
  { name: "chat", handle: chat, body: { question: "지금 확인이 필요한 집은?" } },
];

Deno.test("브라우저의 사전 요청(OPTIONS)과 모든 답에 CORS 머리글이 있다", async () => {
  for (const { handle, body } of both) {
    const { deps, logs } = setup();
    const preflight = await handle(new Request("http://localhost/", { method: "OPTIONS" }), deps);
    assertEquals(preflight.status, 204);
    const allowed = preflight.headers.get("Access-Control-Allow-Headers")!;
    for (const name of ["authorization", "apikey", "content-type", "x-client-info"]) assertStringIncludes(allowed, name);
    assertEquals(logs, []);
    for (const res of [await handle(post(body), deps), await handle(post(body, null), deps)]) {
      assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
      await res.body?.cancel();
    }
  }
});

Deno.test("메서드, 로그인, 역할, 본문을 차례로 본다", async (t) => {
  type Case = [string, () => Request, Options["db"], number, string];
  for (const { name, handle, body } of both) {
    const cases: Case[] = [
      ["GET", () => new Request("http://localhost/"), {}, 405, "method_not_allowed"],
      ["토큰 없음", () => post(body, null), {}, 401, "unauthorized"],
      ["틀린 토큰", () => post(body), { userId: () => Promise.resolve(null) }, 401, "unauthorized"],
      ["보호자", () => post(body), { role: () => Promise.resolve("guardian") }, 403, "not_staff"],
      ["역할이 없는 사람", () => post(body), { role: () => Promise.resolve(null) }, 403, "not_staff"],
      ["보호자는 본문이 틀려도 403", () => post("{"), { role: () => Promise.resolve("guardian") }, 403, "not_staff"],
      ["JSON이 아님", () => post("{"), {}, 400, "invalid_body"],
      ["배열", () => post([]), {}, 400, "invalid_body"],
      ["칸이 없음", () => post({}), {}, 400, "invalid_body"],
      ["인증 서버가 답하지 않음", () => post(body), { userId: () => Promise.reject(new LoadError("auth", "502")) }, 503, "unavailable"],
      ["표 하나를 읽지 못함", () => post(body), { load: () => Promise.reject(new LoadError("alerts", "57014")) }, 503, "unavailable"],
      ["모르는 오류", () => post(body), { load: () => Promise.reject(new Error("상계 1호 비밀")) }, 500, "internal"],
    ];
    for (const [what, req, db, status, code] of cases) {
      await t.step(`${name}: ${what}`, async () => {
        const { deps, reads, logs } = setup({ db });
        const res = await handle(req(), deps);
        assertEquals([res.status, await res.json()], [status, { error: code }]);
        assertEquals(reads, []); // 통과하지 못하면 가구를 읽지 않는다
        assertEquals(logs[0].status, status);
        assertFalse(JSON.stringify(logs).includes("상계"));
      });
    }
  }
});

Deno.test("본문의 값을 검사한다", async () => {
  const { deps } = setup();
  for (const kind of ["monthly", "", null, 1, ["daily"]]) {
    assertEquals(await (await briefing(post({ kind }), deps)).json(), { error: "invalid_body" });
  }
  for (const question of ["", "  ", null, 1, ["알림"]]) {
    assertEquals(await (await chat(post({ question }), deps)).json(), { error: "invalid_body" });
  }
  assertEquals(await (await chat(post({ question: "가".repeat(201) }), deps)).json(), { error: "question_too_long" });
  assertEquals((await chat(post({ question: ` ${"가".repeat(200)} ` }), deps)).status, 200);
});

Deno.test("키나 가구 설정이 없으면 Gemini를 부르지 않고 서버 문장만 준다", async () => {
  const cases: [Record<string, string>, string][] = [
    [{}, "no_key"],
    [{ AI_HOUSEHOLD_IDS: ALL_IDS }, "no_key"],
    [{ GEMINI_API_KEY: KEY }, "no_allowed_households"],
    [{ GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: " , " }, "no_allowed_households"],
  ];
  for (const [env, fallback] of cases) {
    const { deps, sent } = setup({ env });
    const result: BriefingResult = await (await briefing(post({ kind: "daily" }), deps)).json();
    assertEquals([result.summary, result.fallback], [null, fallback]);
    assert(result.facts.length > ALL_HOMES.length);
    const answer: ChatResult = await (await chat(post({ question: "상계 1호 별문제 있나" }), deps)).json();
    assertEquals([answer.by, answer.fallback], ["none", fallback]);
    assertStringIncludes(answer.answer[0], "119");
    assertEquals(sent, []);
  }
});

Deno.test("보이는 집이 하나라도 설정에 없으면 질문을 Gemini로 보내지 않는다", async () => {
  const some = [...idsOf(DATA)].slice(1).join(",");
  for (const question of ["중계 2호 별문제 있나", "어르신이 요즘 통 기운이 없으시대요", "그거 어떻게 됐어?"]) {
    const { deps, sent } = setup({ env: { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: some } });
    const result: ChatResult = await (await chat(post({ question }), deps)).json();
    assertEquals([result.by, result.fallback, sent], ["none", "household_not_allowed", []], question);
  }
  const { deps, sent } = setup({
    env: { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: ALL_IDS },
    gemini: () => reply({ intent: "household_status" }),
  });
  const result: ChatResult = await (await chat(post({ question: "중계 2호 별문제 있나" }), deps)).json();
  assertEquals([result.intent, result.by, sent.length], ["household_status", "ai", 1]);
  assertFalse(sent[0].includes("중계"));
});

Deno.test("브리핑은 설정에 있는 집의 문장만 가려서 보낸다", async () => {
  const { deps, sent } = setup({
    env: { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: idOf("noResponse") },
    gemini: () => reply({ sentences: [] }),
  });
  const result: BriefingResult = await (await briefing(post({ kind: "daily" }), deps)).json();
  assertEquals([result.summary, result.fallback], [null, "bad_response"]);
  assertStringIncludes(sent[0], "가구 A");
  assertFalse(/가구 [B-Z]/.test(JSON.parse(sent[0]).input));
  for (const row of DATA.households) {
    assertFalse(sent[0].includes(row.alias));
    assertFalse(sent[0].includes(row.household_id));
  }
});

Deno.test("맡은 집이 없는 담당자도 답을 받고, Gemini는 부르지 않는다", async () => {
  const { deps, sent } = setup({ data: dataOf([]), env: { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: ALL_IDS } });
  for (const kind of ["daily", "weekly"]) {
    const result: BriefingResult = await (await briefing(post({ kind }), deps)).json();
    assertStringIncludes(result.facts[0].text, "맡은 가구 0곳");
  }
  for (const question of ["지금 확인이 필요한 집은?", "이번 주 알림을 정리해 줘", "별일 없는 거 맞지", "상계 1호 지금 어때?"]) {
    const res = await chat(post({ question }), deps);
    assertEquals(res.status, 200);
    const { answer } = await res.json() as ChatResult;
    assertEquals(answer[0], GUIDE.no_homes);
    assertFalse(/\d+(?:건|곳)|알림이 없|집은 없/.test(answer.join("\n")), question);
  }
  assertEquals(sent, []);
});

Deno.test("기록에는 종류, 시간, 토큰 수, 오류 코드만 남는다", async () => {
  const { deps, logs } = setup({
    env: { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: ALL_IDS },
    gemini: (body) => reply(body.includes("질문:") ? { intent: "household_status" } : { sentences: [{ text: "가구 A는 이상합니다.", facts: [1] }] }),
  });
  await (await chat(post({ question: "상계 1호 별문제 있나, 010-0000-0001" }), deps)).body?.cancel();
  await (await briefing(post({ kind: "weekly" }), deps)).body?.cancel();
  await (await chat(post({ question: "상계 1호 쓰러지신 거야?" }), deps)).body?.cancel();
  const [{ ms: _a, read_ms: _b, ...first }, { ms: _c, read_ms: _d, ...second }, { ms: _e, read_ms: _f, ...third }] = logs;
  assertEquals(first, {
    fn: "chat", status: 200, intent: "household_status", by: "ai", fallback: null, calls: 1, tokens: { input: 11, output: 7, thought: 0 },
  });
  assertEquals(second, {
    fn: "briefing", status: 200, kind: "weekly", fallback: "check_failed", calls: 2, tokens: { input: 22, output: 14, thought: 0 },
  });
  assertEquals([third.intent, third.by], ["emergency", "rule"]);
  const text = JSON.stringify(logs);
  for (const secret of [...DATA.households.map((r) => r.alias), "별문제", "010", "이상합니다", "쓰러", USER, TOKEN, KEY]) {
    assertFalse(text.includes(secret), secret);
  }
});

Deno.test("AI나 조회가 답하지 않아도 한도 안에 끝난다", async () => {
  const limits = { readMs: 60, totalMs: 150 };
  const env = { GEMINI_API_KEY: KEY, AI_HOUSEHOLD_IDS: ALL_IDS };
  const silent = () => new Promise<Response>(() => {});
  const started = performance.now();
  const slowAi = await (await chat(post({ question: "상계 1호 별문제 있나" }), setup({ env, gemini: silent }).deps, limits)).json();
  assertEquals([slowAi.fallback, slowAi.by], ["timeout", "none"]);
  const summary = await (await briefing(post({ kind: "daily" }), setup({ env, gemini: silent }).deps, limits)).json();
  assertEquals([summary.summary, summary.fallback], [null, "timeout"]);
  const { deps, logs } = setup({ db: { load: () => new Promise(() => {}) } });
  const slowDb = await briefing(post({ kind: "daily" }), deps, limits);
  assertEquals([slowDb.status, await slowDb.json(), logs[0].error], [503, { error: "unavailable" }, "unavailable:timeout"]);
  assert(performance.now() - started < 1500);
});

// ---------- 나누어 읽기 ----------

/** 한도(cap)를 넘으면 말없이 자르는 서버. */
const server = (rows: { id: number }[], cap: number, onPage?: (page: number) => void) => {
  let pages = 0;
  return (from: number, to: number) => {
    onPage?.(pages++);
    return Promise.resolve({ data: rows.slice(from, Math.min(to + 1, from + cap)), error: null, count: rows.length });
  };
};
const numbered = (n: number) => Array.from({ length: n }, (_, id) => ({ id }));
const key = (row: { id: number }) => String(row.id);

Deno.test("한도를 넘는 줄도 빠짐없이 읽는다", async () => {
  for (const [n, cap] of [[0, 1000], [999, 1000], [1000, 1000], [1001, 1000], [3360, 1000], [2500, 300]]) {
    assertEquals(await readAll("t", server(numbered(n), cap), key), numbered(n), `${n}줄, 한도 ${cap}`);
  }
});

Deno.test("읽는 사이에 바뀌면 다시 읽고, 끝내 빠지면 오류로 끝낸다", async () => {
  const rows = numbered(1500);
  const shifted = await readAll("t", server(rows, 1000, (page) => page === 1 && rows.unshift({ id: -1 })), key);
  assertEquals(shifted.length, 1501);
  // 1001줄이 999줄로 줄면 두 번째 쪽의 자리가 없어져 416(PGRST103)이 온다.
  let shrinking = numbered(1001);
  const gone = await readAll("t", (from, to) => {
    if (from === 0) return server(shrinking, 1000)(from, to);
    shrinking = numbered(999);
    return Promise.resolve({ data: null, error: { code: "PGRST103" }, count: null });
  }, key);
  assertEquals(gone.length, 999);
  const moving = numbered(1500);
  await assertRejects(() => readAll("t", server(moving, 1000, () => moving.unshift({ id: -moving.length })), key), LoadError, "t:incomplete");
  await assertRejects(() => readAll("t", () => Promise.resolve({ data: [], error: null, count: 5 })), LoadError, "t:incomplete");
  await assertRejects(() => readAll("t", () => Promise.resolve({ data: [], error: null, count: null })), LoadError, "t:no_count");
  await assertRejects(() => readAll("t", () => Promise.resolve({ data: null, error: { code: "42501" }, count: null })), LoadError, "t:42501");
  // DB의 글은 오류에 담지 않는다.
  await assertRejects(() => readAll("t", () => Promise.resolve({ data: null, error: { code: "상계 1호 없음" }, count: null })), LoadError, "t:unknown");
});

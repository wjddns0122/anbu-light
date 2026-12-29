// mcp 함수의 시험. 가짜 연결만 쓴다 (네트워크, 비밀값 없이 돈다). 진짜 DB의 권한은 briefing-local-test.ts에서 본다.
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/mcp-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { activityFact, attentionFacts, householdStatusFacts, visitPendingFacts, weeklyAlertFacts } from "../_shared/briefing/facts.ts";
import { LoadError } from "../_shared/briefing/load.ts";
import type { BriefingData } from "../_shared/briefing/types.ts";
import type { LogLine, StaffDb, StaffDeps } from "../_shared/staff-function.ts";
import { handle } from "../mcp/handler.ts";
import { ALL_HOMES, dataOf, HOMES, idOf, NOW, pick } from "./briefing-fixtures.ts";

const TOKEN = "header.payload.signature";
const USER = "00000000-0000-4000-8000-00000000abcd";
const DATA = pick(...ALL_HOMES);
const NAMES = ["attention", "household_status", "weekly_alerts", "activity", "visit_pending"];
const LEFT_OUT = "설정에 없는 집은 넣지 않았습니다.";
const allow = (...ids: string[]) => ({ AI_HOUSEHOLD_IDS: ids.join(",") });

function setup({ env = {}, data = DATA, db = {} }: { env?: Record<string, string>; data?: BriefingData; db?: Partial<StaffDb> } = {}) {
  const logs: LogLine[] = [];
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
    fetch: () => {
      throw new Error("Gemini를 부르면 안 된다");
    },
    now: () => NOW,
    log: (line) => logs.push(line),
  };
  return { deps, logs, reads };
}

/** headers에 null을 주면 그 머리글을 뺀다. */
const post = (body: unknown, headers: Record<string, string | null> = {}) => {
  const all = { "Content-Type": "application/json", Accept: "application/json, text/event-stream", Authorization: `Bearer ${TOKEN}`, ...headers };
  return new Request("http://localhost/mcp", {
    method: "POST",
    headers: Object.entries(all).filter((h): h is [string, string] => h[1] !== null),
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
};
type Rpc = {
  // deno-lint-ignore no-explicit-any
  result?: any;
  error?: { code: number; message: string };
};
/** 답은 JSON이나 SSE로 온다. */
async function rpc(res: Response): Promise<Rpc> {
  const text = await res.text();
  if (!res.headers.get("Content-Type")?.includes("text/event-stream")) return JSON.parse(text);
  return JSON.parse(text.split("\n").filter((line) => line.startsWith("data:")).map((line) => line.slice(5).trim()).findLast(Boolean)!);
}
const request = (method: string, params: Record<string, unknown> = {}) => ({ jsonrpc: "2.0", id: 1, method, params });
const INIT = request("initialize", { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "test", version: "1" } });

async function call(deps: StaffDeps, name: string, args: Record<string, unknown> = {}) {
  const res = await handle(post(request("tools/call", { name, arguments: args })), deps);
  assertEquals(res.status, 200);
  const { result } = await rpc(res);
  return { text: result.content.map((c: { text: string }) => c.text).join("\n") as string, isError: result.isError === true };
}
const ONE = ["household_status", "activity"];
const argsFor = (name: string, household = "가구 A") => ONE.includes(name) ? { household } : {};

Deno.test("초기화하면 읽기 전용 서버와 안내를 준다. 세션은 없다", async () => {
  const { deps, reads } = setup();
  const res = await handle(post(INIT), deps);
  assertEquals([res.status, res.headers.get("Mcp-Session-Id"), res.headers.get("Cache-Control")], [200, null, "no-store"]);
  const { result } = await rpc(res);
  assertEquals([result.protocolVersion, result.serverInfo.name, Object.keys(result.capabilities)], ["2025-11-25", "anbu-light", ["tools"]]);
  for (const text of ["119", "위급을 판단하지 않습니다", "건강"]) assertStringIncludes(result.instructions, text);
  const ready = await handle(post({ jsonrpc: "2.0", method: "notifications/initialized" }), deps);
  await ready.body?.cancel();
  assertEquals(ready.status, 202);
  assertEquals(reads, []);
});

Deno.test("도구는 다섯 개이고 모두 읽기 전용이다", async () => {
  const { result } = await rpc(await handle(post(request("tools/list")), setup().deps));
  assertEquals(result.tools.map((t: { name: string }) => t.name), NAMES);
  for (const tool of result.tools) {
    assertEquals([tool.annotations.readOnlyHint, tool.annotations.destructiveHint], [true, false]);
    assertStringIncludes(tool.description, "건강 상태나 위급한지는 알 수 없다");
    assertEquals([tool.inputSchema.required ?? [], tool.inputSchema.additionalProperties], [ONE.includes(tool.name) ? ["household"] : [], false]);
  }
});

Deno.test("2026-07-28 규격의 요청(초기화 없이 한 번에)도 된다", async () => {
  const { deps } = setup({ env: allow(idOf("noResponse")) });
  const modern = (method: string, params: Record<string, unknown>, name?: string) =>
    post(
      request(method, {
        ...params,
        _meta: {
          "io.modelcontextprotocol/protocolVersion": "2026-07-28",
          "io.modelcontextprotocol/clientInfo": { name: "test", version: "1" },
          "io.modelcontextprotocol/clientCapabilities": {},
        },
      }),
      { "MCP-Protocol-Version": "2026-07-28", "Mcp-Method": method, ...(name ? { "Mcp-Name": name } : {}) },
    );
  const { result: list } = await rpc(await handle(modern("tools/list", {}), deps));
  assertEquals(list.tools.length, 5);
  const { result } = await rpc(await handle(modern("tools/call", { name: "attention", arguments: {} }, "attention"), deps));
  assertStringIncludes(result.content[0].text, "지금 확인이 필요한 집은 1곳입니다.");
  // 끝나지 않는 구독 연결은 받지 않는다.
  const listen = await rpc(await handle(modern("subscriptions/listen", { notifications: { toolsListChanged: true } }), deps));
  assert(listen.error);
});

Deno.test("로그인, 역할, 메서드, Origin을 모든 요청에서 본다", async (t) => {
  const cases: [string, Request, Partial<StaffDb>, number, string][] = [
    ["토큰 없음", post(INIT, { Authorization: null }), {}, 401, "unauthorized"],
    ["틀린 토큰", post(INIT), { userId: () => Promise.resolve(null) }, 401, "unauthorized"],
    ["보호자", post(INIT), { role: () => Promise.resolve("guardian") }, 403, "not_staff"],
    ["보호자의 도구 목록", post(request("tools/list")), { role: () => Promise.resolve("guardian") }, 403, "not_staff"],
    ["보호자의 도구 호출", post(request("tools/call", { name: "attention", arguments: {} })), { role: () => Promise.resolve("guardian") }, 403, "not_staff"],
    ["역할이 없는 사람", post(INIT), { role: () => Promise.resolve(null) }, 403, "not_staff"],
    ["GET", new Request("http://localhost/mcp"), {}, 405, "method_not_allowed"],
    ["DELETE", new Request("http://localhost/mcp", { method: "DELETE" }), {}, 405, "method_not_allowed"],
    ["웹 화면", post(INIT, { Origin: "https://example.com" }), {}, 403, "origin_not_allowed"],
    ["인증 서버가 답하지 않음", post(INIT), { userId: () => Promise.reject(new LoadError("auth", "502")) }, 503, "unavailable"],
    ["모르는 오류", post(INIT), { role: () => Promise.reject(new Error("상계 1호 비밀")) }, 500, "internal"],
  ];
  for (const [what, req, db, status, error] of cases) {
    await t.step(what, async () => {
      const { deps, logs, reads } = setup({ db, env: allow(idOf("noResponse")) });
      const res = await handle(req, deps);
      assertEquals([res.status, await res.json()], [status, { error }]);
      assertEquals(res.headers.get("WWW-Authenticate"), status === 401 ? "Bearer" : null);
      assertEquals([reads, logs.length, logs[0].status], [[], 1, status]);
      assertFalse(JSON.stringify(logs).includes("상계"));
    });
  }
});

Deno.test("채팅과 같은 사실 문장을 가린 이름으로 준다", async () => {
  const ids = ALL_HOMES.map(idOf);
  const { deps } = setup({ env: allow(...ids) });
  const label = (i: number) => `가구 ${"ABCDEFGH"[i]}`;
  const masked = { ...DATA, households: DATA.households.map((r) => ({ ...r, alias: label(ids.indexOf(r.household_id)) })) };
  const row = (name: typeof ALL_HOMES[number]) => masked.households.find((r) => r.household_id === idOf(name))!;
  const quiet = row("quiet");
  const expected: [string, Record<string, unknown>, { text: string }[]][] = [
    ["attention", {}, attentionFacts(masked, NOW)],
    ["weekly_alerts", {}, weeklyAlertFacts(masked, NOW, null)],
    ["visit_pending", {}, visitPendingFacts(masked, null)],
    ["household_status", { household: quiet.alias }, householdStatusFacts(quiet, masked, NOW)],
    ["activity", { household: quiet.alias }, [activityFact(quiet, masked, NOW)]],
  ];
  for (const [name, args, facts] of expected) {
    const { text, isError } = await call(deps, name, args);
    assertFalse(isError);
    const lines = text.split("\n");
    assertEquals(lines.slice(1, -1), facts.map((f) => f.text), name);
    assertStringIncludes(lines[0], ids.map((_, i) => label(i)).join(", "));
    assertStringIncludes(lines.at(-1)!, "119");
    assertStringIncludes(lines.at(-1)!, "위급을 판단하지 않습니다");
    assertFalse(text.includes(LEFT_OUT));
    for (const r of DATA.households) for (const secret of [r.alias, r.household_id]) assertFalse(text.includes(secret));
  }
  // 열린 알림이 있는 집의 활동은 알림이 먼저다.
  const urgent = (await call(deps, "activity", { household: row("noResponse").alias })).text.split("\n");
  assertStringIncludes(urgent[1], "기관 단계");
  assertStringIncludes(urgent[2], "최근 7일 움직임");
});

Deno.test("설정이 비어 있으면 자료를 읽지도 주지도 않는다", async () => {
  for (const env of [{}, allow(" ", " ")] as Record<string, string>[]) {
    const { deps, reads } = setup({ env });
    for (const name of NAMES) {
      const { text } = await call(deps, name, argsFor(name));
      for (const part of ["볼 수 있는 집이 없습니다", "확인이 필요한 집이 없다는 뜻이 아니니", "119"]) assertStringIncludes(text, part);
      assertFalse(/\d+(?:곳|건)|가구 [A-Z]/.test(text));
    }
    assertEquals(reads, []);
  }
});

Deno.test("설정에 없는 집은 이름, 숫자, 수로 새지 않는다", async () => {
  const kept = ["handled", "quiet"] as const;
  const env = allow(...kept.map(idOf));
  const all = setup({ env });
  const alone = setup({ env, data: pick(...kept) });
  const two = setup({ env, data: pick(...kept, "offlineEarly", "noRecord") }); // 보호자 단계 알림이 열린 집과 기록이 오지 않는 집
  for (const name of NAMES) {
    for (const household of ONE.includes(name) ? ["가구 A", "가구 B", "가구 C", "중계 2호"] : [""]) {
      const { text } = await call(all.deps, name, argsFor(name, household));
      const lines = text.split("\n");
      assertStringIncludes(lines[1], LEFT_OUT);
      // 안내 한 줄을 빼면, 그 집들이 아예 없을 때의 답과 글자까지 같다. 뺀 집이 몇 곳이든 같다.
      assertEquals(lines.toSpliced(1, 1).join("\n"), (await call(alone.deps, name, argsFor(name, household))).text);
      assertEquals(text, (await call(two.deps, name, argsFor(name, household))).text);
    }
  }
  assertStringIncludes((await call(all.deps, "attention")).text, "기관 단계 알림이 열린 집은 없습니다.");
  // 맡은 집이 모두 설정에 없으면 자료 없이 안내만 준다.
  const none = setup({ env, data: pick("emergency") });
  assertStringIncludes((await call(none.deps, "attention")).text, "볼 수 있는 집이 없습니다");
});

Deno.test("없다고 답할 때도 기록이 오지 않는 집과 보호자 단계 알림을 가린 이름으로 함께 준다", async () => {
  // 설정에 없는 emergency(기관 단계)와 offline(끊김)은 어느 문장에도 세지 않는다.
  const data = pick("emergency", "offline", "offlineEarly", "noRecord", "quiet");
  const facts = async (env: Record<string, string>, name: string) => (await call(setup({ env, data }).deps, name)).text.split("\n").slice(2, -1);
  const early = await facts(allow(idOf("quiet"), idOf("noRecord"), idOf("offlineEarly")), "attention");
  assertEquals(early.slice(0, 3), [
    "기관 단계 알림이 열린 집은 없습니다.",
    "기기에서 지금 기록이 오지 않는 집은 2곳입니다: 가구 C, 가구 B.",
    "보호자 단계 알림이 열린 집은 1곳입니다.",
  ]);
  assertEquals(early.length, 4);
  assertStringIncludes(early[3], "가구 C: 마지막 수신");
  const none = await facts(allow(idOf("quiet"), idOf("noRecord")), "weekly_alerts");
  assertEquals(none.length, 2);
  assertStringIncludes(none[0], "알림이 없었습니다.");
  assertEquals(none[1], "기기에서 지금 기록이 오지 않는 집은 1곳입니다: 가구 B.");
});

Deno.test("활동을 물어도 지금 기록이 오지 않으면 먼저 말한다", async () => {
  const data = pick("quiet", "noRecord");
  data.households[0].last_seen_at = "2026-12-27T14:00:00+09:00"; // 열린 알림은 없다
  const { deps } = setup({ env: allow(idOf("quiet"), idOf("noRecord")), data });
  const lines = async (household: string) => (await call(deps, "activity", { household })).text.split("\n").slice(1, -1);
  const [cut, week, ...rest] = await lines("가구 A");
  assertStringIncludes(cut, "가구 A: 기기 연결이 끊겨 있습니다. 마지막 수신은 12월 27일 14시이고 24시간 30분 지났습니다.");
  assertStringIncludes(week, "최근 7일 움직임은 하루 평균");
  assertEquals(rest, []);
  assertStringIncludes((await lines("가구 B"))[0], "한 번도 기록을 보내지 않았습니다");
});

Deno.test("같은 집은 상태, 순서, 배정이 바뀌어도 같은 이름이다", async () => {
  const env = allow(idOf("quiet"), idOf("emergency"), idOf("noResponse"));
  const homes = [HOMES.noResponse, HOMES.emergency, HOMES.quiet];
  const temp = async (data: BriefingData, household: string) => (await call(setup({ env, data }).deps, "household_status", { household })).text;
  const warm = (list: typeof homes) => {
    const data = dataOf(list);
    for (const row of data.households) if (row.household_id === idOf("noResponse")) row.temp_c = 27.5;
    return data;
  };
  for (const data of [warm(homes), warm(homes.toReversed()), warm([HOMES.noResponse, HOMES.quiet]), warm([HOMES.noResponse])]) {
    assertStringIncludes(await temp(data, "가구 C"), "가구 C: 마지막으로 잰 실내 온도는 27.5도");
  }
  // 상태가 바뀌어 대시보드의 순서가 달라진 경우
  const changed = warm(homes);
  changed.alerts = [];
  for (const row of changed.households) Object.assign(row, { status: "normal", status_rank: 5, agency_alert_count: 0 });
  assertStringIncludes(await temp(changed, "가구 C"), "가구 C: 마지막으로 잰 실내 온도는 27.5도");
  for (const spelling of ["가구C", " 가구 c "]) assertStringIncludes(await temp(warm(homes), spelling), "27.5도");
});

Deno.test("잘못된 인자와 없는 도구는 자료 없이 오류로 답한다", async () => {
  const { deps, logs } = setup({ env: allow(idOf("quiet")) });
  const wrong: [string, Record<string, unknown>][] = [
    ["household_status", {}], ["household_status", { household: 1 }], ["activity", { household: "가구 A", days: 30 }],
    ["weekly_alerts", { household: "가구 A" }], ["household_status", { household: "가구 Z" }], ["household_status", { household: "" }],
    ["activity", { household: "김지어낸 010-0000-0000" }],
  ];
  for (const [name, args] of wrong) {
    const { text, isError } = await call(deps, name, args);
    assert(isError, JSON.stringify(args));
    assertFalse(/움직임|22\.0도|알림은|지어낸|010/.test(text), text);
  }
  assertEquals(logs.map((l) => l.error), ["unknown_household", "unknown_household", "unknown_household"]);
  const missing = await rpc(await handle(post(request("tools/call", { name: "run_sql", arguments: {} })), deps));
  assertEquals(missing.error?.code, -32602);
  const broken = await handle(post("{"), deps);
  await broken.body?.cancel();
  assertEquals(broken.status, 400);
  const large = await handle(post(request("tools/call", { name: "activity", arguments: { household: "가".repeat(70_000) } })), deps);
  await large.body?.cancel();
  assertEquals(large.status, 413);
});

Deno.test("읽지 못하면 0건이나 정상으로 읽히지 않게 답하고, 한도 안에 끝난다", async () => {
  const cases: [Partial<StaffDb>, string][] = [
    [{ load: () => Promise.reject(new LoadError("alerts", "57014")) }, "unavailable:alerts:57014"],
    [{ load: () => Promise.reject(new Error("상계 1호 비밀")) }, "internal:Error"],
    [{ load: () => new Promise(() => {}) }, "unavailable:timeout"],
  ];
  for (const [db, error] of cases) {
    const { deps, logs } = setup({ db, env: allow(idOf("quiet")) });
    const res = await handle(post(request("tools/call", { name: "attention", arguments: {} })), deps, { readMs: 60, totalMs: 1000 });
    const { result } = await rpc(res);
    assertEquals([result.isError, logs[0].error], [true, error]);
    assertStringIncludes(result.content[0].text, "알림이 없거나 정상이라는 뜻이 아닙니다");
    assertStringIncludes(result.content[0].text, "119");
    assertFalse((JSON.stringify(logs) + result.content[0].text).includes("상계"));
  }
  const { deps } = setup({ db: { userId: () => new Promise(() => {}) } });
  assertEquals((await handle(post(INIT), deps, { readMs: 60, totalMs: 1000 })).status, 503);
});

Deno.test("본문이 끝나지 않거나 도중에 취소된 요청도 한도가 되면 닫힌다", async () => {
  const limits = { readMs: 60, totalMs: 150 };
  const started = performance.now();
  const { deps } = setup({ env: allow(idOf("quiet")) });
  const endless = new Request("http://localhost/mcp", {
    method: "POST",
    headers: post(INIT).headers,
    body: new ReadableStream({ start: (c) => c.enqueue(new TextEncoder().encode('{"jsonrpc":')) }),
  });
  const res = await handle(endless, deps, limits);
  await res.body?.cancel();
  assertEquals(res.status, 400);
  // 부르자마자 취소한 요청에는 SDK가 답하지 않는다. 연결만 닫힌다.
  const cancelled = [request("tools/call", { name: "attention", arguments: {} }), { jsonrpc: "2.0", method: "notifications/cancelled", params: { requestId: 1 } }];
  await (await handle(post(cancelled), deps, limits)).text();
  assert(performance.now() - started < 1500);
});

Deno.test("기록에는 도구 이름, 시간, 오류 코드만 남는다", async () => {
  const { deps, logs } = setup({ env: allow(idOf("noResponse")) });
  await call(deps, "household_status", { household: "가구 A" });
  await call(deps, "activity", { household: "상계 1호" });
  assertEquals(logs.map(({ ms: _, ...line }) => line), [
    { fn: "mcp", status: 200, tool: "household_status" },
    { fn: "mcp", status: 200, tool: "activity", error: "unknown_household" },
  ]);
});

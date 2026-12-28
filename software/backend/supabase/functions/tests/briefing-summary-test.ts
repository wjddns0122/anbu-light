// AI 브리핑의 Gemini 연결, 요약 검사, 대체 동작 단위 시험. 가짜 AI만 쓴다 (네트워크, 키 없이 돈다).
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/briefing-summary-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { type Ai, AiError, DEFAULT_MODEL, geminiAi, readSettings } from "../_shared/briefing/ai.ts";
import { createBriefing } from "../_shared/briefing/briefing.ts";
import { checkSummary, type ProblemCode, type SummarySentence } from "../_shared/briefing/check.ts";
import { briefingFacts, type BriefingKind } from "../_shared/briefing/facts.ts";
import { createMask } from "../_shared/briefing/mask.ts";
import type { BriefingData } from "../_shared/briefing/types.ts";
import { ALL_HOMES, dataOf, HOMES, idOf, idsOf, manyHomes, NOW, pick } from "./briefing-fixtures.ts";

const KEY = "test-gemini-key";
const USAGE = { input: 10, output: 5, thought: 0 };
const settings = (key: string | undefined = KEY) =>
  readSettings((name) => ({ GEMINI_API_KEY: key, AI_HOUSEHOLD_IDS: "a, b" } as Record<string, string | undefined>)[name]);

/** 정해 둔 답을 차례로 주는 가짜 AI. */
function fakeAi(...replies: (SummarySentence[] | string)[]) {
  const inputs: string[] = [];
  const ai: Ai = (request) => {
    inputs.push(request.input);
    const reply = replies[Math.min(inputs.length, replies.length) - 1];
    return Promise.resolve({ text: typeof reply === "string" ? reply : JSON.stringify({ sentences: reply }), usage: USAGE });
  };
  return { ai, inputs };
}

/** 가린 자료와 그 사실 문장. cite는 글이 들어 있는 문장의 번호를 찾는다. */
function setup(kind: BriefingKind, data: BriefingData) {
  const mask = createMask(data.households);
  const facts = briefingFacts(kind, { ...data, households: mask.households(data.households) }, NOW, idsOf(data));
  const cite = (...parts: string[]) =>
    parts.map((part) => {
      const fact = facts.find((f) => f.text.includes(part));
      if (!fact) throw new Error(`없는 문장: ${part}`);
      return fact.id;
    });
  const codes = (...sentences: SummarySentence[]): ProblemCode[] => [
    ...new Set(checkSummary(sentences, facts, mask.label).map((p) => p.code)),
  ];
  return { facts, cite, codes };
}

// 가구 A = 상계 1호(무응답, 기관 단계), 가구 B = 하계 3호(방문 결과 없음), 가구 C = 하계 8호(알림 3건, 움직임 늘어남)
const DATA = () => pick("noResponse", "visitPending", "handled");
const daily = setup("daily", DATA());
const weekly = setup("weekly", DATA());
const GOOD: SummarySentence = {
  text: "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았으며, 가구 B는 방문을 요청했으나 방문 결과가 아직 없습니다.",
  facts: daily.cite("가구 A: 12월 28일", "가구 B: 12월 26일"),
};

Deno.test("맞는 요약은 통과한다", () => {
  assertEquals(daily.codes(GOOD), []);
  assertEquals(
    daily.codes({
      text: "지금 확인이 필요한 집은 1곳이며, 12월 27일 0시부터 지금까지 알림은 2건입니다.",
      facts: daily.cite("맡은 가구", "알림은 2건"),
    }, GOOD),
    [],
  );
  assertEquals(
    weekly.codes(
      { ...GOOD, facts: weekly.cite("가구 A: 12월 28일", "가구 B: 12월 26일") },
      {
        text: "가구 C의 움직임은 하루 평균 120회로 그 전 7일의 72회보다 늘었고, 가구 A는 48회로 줄었습니다.",
        facts: weekly.cite("가구 C: 최근 7일 움직임", "가구 A: 최근 7일 움직임"),
      },
    ),
    [],
  );
});

Deno.test("틀린 요약을 잡는다", async (t) => {
  const A = daily.cite("가구 A: 12월 28일");
  const B = daily.cite("가구 B: 12월 26일");
  const stage = "가구 A는 무응답 알림이 기관 단계이고, ";
  const pending = "가구 B는 방문 결과가 아직 없습니다.";
  const cases: [string, ProblemCode, SummarySentence[]][] = [
    ["숫자 바뀜", "number", [GOOD, { text: "12월 27일 0시부터 지금까지 알림은 3건입니다.", facts: daily.cite("알림은 2건") }]],
    ["우리말 숫자 바뀜", "number", [GOOD, { text: "지금 확인이 필요한 집은 네 곳입니다.", facts: daily.cite("맡은 가구") }]],
    ["같은 사실의 다른 숫자를 붙임", "number", [GOOD, { text: "지금 확인이 필요한 집은 3곳입니다.", facts: daily.cite("맡은 가구") }]],
    ["다른 집의 숫자를 가져옴", "number", [{ text: `${stage}12월 26일에 생겼으며, ${pending}`, facts: [...A, ...B] }]],
    ["없는 가구", "household", [GOOD, { text: "가구 D는 무응답 알림이 있습니다.", facts: A }]],
    ["근거에 없는 가구", "household", [{ text: stage + pending, facts: A }]],
    ["이름을 줄여 씀", "household", [GOOD, { text: "가구 A와 B는 무응답 알림입니다.", facts: [...A, ...B] }]],
    ["할 일 남은 집 빠짐", "missing_household", [{ text: "가구 A는 무응답 알림이 기관 단계입니다.", facts: A }]],
    ["기관 단계 빠짐", "missing_stage", [{ text: `가구 A는 무응답 알림을 아직 아무도 확인하지 않았고, ${pending}`, facts: [...A, ...B] }]],
    ["방문 결과 빠짐", "missing_visit", [{ text: `${stage}가구 B는 무응답 알림이 외출로 종료되었습니다.`, facts: [...A, ...B] }]],
    ["뜻 뒤집힘: 방문 결과 있음", "meaning", [{ text: `${stage}가구 B는 방문 결과가 있습니다.`, facts: [...A, ...B] }]],
    ["뜻 뒤집힘: 방문을 마침", "meaning", [GOOD, { text: "가구 B는 방문을 마쳤습니다.", facts: B }]],
    ["뜻 뒤집힘: 확인함", "meaning", [{ text: `가구 A는 기관 단계 무응답 알림을 보호자가 확인했고, ${pending}`, facts: [...A, ...B] }]],
    ["뜻 뒤집힘: 종료됨", "meaning", [{ text: `가구 A는 기관 단계 무응답 알림이 종료되었고, ${pending}`, facts: [...A, ...B] }]],
    ["다른 집에 기관 단계", "meaning", [{ text: `${stage}가구 B는 기관 단계이며 방문 결과가 없습니다.`, facts: [...A, ...B] }]],
    ["종료 사유 바뀜", "meaning", [GOOD, { text: "가구 B의 알림은 병원으로 종료되었습니다.", facts: B }]],
    ["건강 추측", "banned_word", [GOOD, { text: "가구 A는 건강이 나빠졌을 수 있습니다.", facts: A }]],
    ["원인 추측", "banned_word", [GOOD, { text: "가구 B는 외출 때문에 무응답이었습니다.", facts: B }]],
    ["추측하는 말끝", "banned_word", [GOOD, { text: "가구 A는 무응답인 것 같습니다.", facts: A }]],
    ["없는 근거 번호", "evidence", [GOOD, { text: "가구 A는 무응답 알림입니다.", facts: [...A, 99] }]],
    ["근거 번호 없음", "evidence", [GOOD, { text: "확인했습니다.", facts: [] }]],
    ["네 문장", "shape", [GOOD, { text: "가구 A는 무응답입니다. 가구 A는 무응답입니다. 가구 A는 무응답입니다.", facts: A }]],
  ];
  for (const [name, code, sentences] of cases) {
    await t.step(name, () => assert(daily.codes(...sentences).includes(code), JSON.stringify(daily.codes(...sentences))));
  }
});

Deno.test("주간 요약에서 뒤집힌 뜻을 잡는다", async (t) => {
  const C = weekly.cite("가구 C: 최근 7일 움직임");
  const closed = weekly.cite("종료되지 않은 알림은 1건");
  const cases: [string, SummarySentence, ProblemCode?][] = [
    ["늘어난 것을 줄었다고 함", { text: "가구 C의 움직임은 하루 평균 120회로 줄었습니다.", facts: C }],
    ["그 전 7일과 바꿈", { text: "가구 C의 최근 7일 움직임은 하루 평균 72회입니다.", facts: C }, "number"],
    ["움직임이 없다고 함", { text: "가구 C는 움직임이 없었습니다.", facts: C }],
    ["근거에 없는 움직임을 덧붙임", { text: "최근 7일 알림은 5건이고 움직임이 있습니다.", facts: closed }],
    ["한 집의 말에 전체를 센 말을 섞음", { text: "가구 C의 최근 7일 알림은 모두 3건이고 종료되지 않은 알림은 1건입니다.", facts: [...closed, ...weekly.cite("가구 C: 최근 7일 알림")] }],
    ["남은 알림이 있는데 모두 종료라고 함", { text: "이번 주 알림은 모두 종료되었습니다.", facts: closed }],
  ];
  for (const [name, sentence, code = "meaning"] of cases) {
    await t.step(name, () => assert(weekly.codes(sentence).includes(code)));
  }

  const none = setup("weekly", pick("noRecord"));
  const facts = none.cite("움직임 기록이 없어");
  assertEquals(none.codes({ text: "가구 A는 최근 7일 움직임 기록이 없습니다.", facts }), []);
  assertEquals(none.codes({ text: "가구 A는 최근 7일 움직임이 없었습니다.", facts }), ["meaning"]);
  assertEquals(none.codes({ text: "가구 A는 최근 7일 움직임 기록이 있습니다.", facts }), ["meaning"]);
  const noAlert = none.cite("알림이 없었습니다");
  assertEquals(none.codes({ text: "최근 7일 알림이 없었습니다.", facts: noAlert }), []);
  assertEquals(none.codes({ text: "최근 7일 동안 알림이 있었습니다.", facts: noAlert }), ["meaning"]);
  // 맞는 말을 자리만 잘못 쓴 것이면, 뜻을 바꾸지 말고 옮기라고 알린다.
  const [problem] = checkSummary([{ text: "가구 A는 알림이 없었습니다.", facts: [...facts, ...noAlert] }], none.facts, () => "가구 A");
  assertStringIncludes(problem.message, "뜻을 바꾸지 말고");

  const test = setup("daily", pick("test"));
  const alert = test.cite("시험 비상 알림");
  assertEquals(test.codes({ text: "가구 A는 시험 비상 알림이 기관 단계입니다.", facts: alert }), []);
  assertEquals(test.codes({ text: "가구 A는 비상 알림이 기관 단계입니다.", facts: alert }), ["missing_test"]);
});

Deno.test("여러 집을 묶어 말하면 모든 집의 근거가 있어야 한다", () => {
  const s = setup("daily", pick("noResponse", "offline", "visitPending"));
  const facts = s.cite("가구 A: 12월", "가구 B: 마지막 수신", "가구 C: 12월");
  assertEquals(s.codes({ text: "기관 단계인 두 곳은 가구 A와 가구 B이고, 가구 C는 방문 결과가 없습니다.", facts }), []);
  assert(s.codes({ text: "가구 A, 가구 B, 가구 C는 기관 단계이고 방문 결과가 없습니다.", facts }).includes("meaning"));
});

// ---------- 요약의 흐름 ----------

const options = (ai: Ai | null, data: BriefingData) => ({ ai, allowedHouseholds: idsOf(data), now: NOW });

Deno.test("통과한 요약은 별칭으로 되돌리고 사실 문장과 함께 준다", async () => {
  const { ai, inputs } = fakeAi([GOOD]);
  const { result, trace } = await createBriefing("daily", DATA(), options(ai, DATA()));
  assertEquals(inputs.length, 1);
  assertEquals(result.fallback, null);
  assertEquals(result.notice, null);
  assertStringIncludes(result.summary![0].text, "상계 1호는 무응답 알림이 기관 단계이고");
  assertEquals(result.facts.length, daily.facts.length);
  assert(result.facts.some((f) => f.text.startsWith("상계 1호:")));
  assertEquals(trace.usage, USAGE);
});

Deno.test("어긋나면 틀린 곳을 알려 한 번만 다시 쓰게 하고, 또 어긋나면 서버 문장만 준다", async () => {
  const bad = [{ text: "가구 A는 무응답 알림이 기관 단계입니다.", facts: daily.cite("가구 A: 12월 28일") }];
  const fixed = fakeAi(bad, [GOOD]);
  const good = await createBriefing("daily", DATA(), options(fixed.ai, DATA()));
  assertEquals([good.result.fallback, fixed.inputs.length], [null, 2]);
  assertStringIncludes(fixed.inputs[1], "가구 B: 할 일이 남은 집인데 빠졌습니다.");

  const stubborn = fakeAi(bad);
  const { result } = await createBriefing("daily", DATA(), options(stubborn.ai, DATA()));
  assertEquals([result.summary, result.fallback, stubborn.inputs.length], [null, "check_failed", 2]);
  assertEquals(result.facts.length, daily.facts.length);
});

Deno.test("나가는 요청에 별칭, 전화번호 모양, 가구 ID, 설정에 없는 가구의 문장이 없다", async () => {
  const data = pick(...ALL_HOMES);
  data.households[0].alias = "상계 010-0000-0001"; // 별칭 칸에 번호를 적은 경우
  const hidden = idOf("emergency");
  const allowed = new Set([...idsOf(data)].filter((id) => id !== hidden));
  const bodies: string[] = [];
  const fetcher: typeof fetch = (_, init) => {
    bodies.push(String(init?.body));
    return Promise.resolve(Response.json({
      status: "completed",
      steps: [{ type: "model_output", content: [{ type: "text", text: JSON.stringify({ sentences: [{ text: "가구 B는 비상입니다.", facts: [1] }] }) }] }],
    }));
  };
  for (const kind of ["daily", "weekly"] as const) {
    const { result } = await createBriefing(kind, data, { ai: geminiAi(settings(), fetcher), allowedHouseholds: allowed, now: NOW });
    assertEquals(result.fallback, "check_failed");
    assert(result.facts.some((f) => f.text.startsWith("중계 2호: 12월 28일 13시 52분에 생긴 비상")));
  }
  assertEquals(bodies.length, 4); // 다시 쓰게 한 요청까지 본다
  const mask = createMask(data.households);
  for (const body of bodies) {
    for (const h of data.households) assertFalse(body.includes(h.alias) || body.includes(h.household_id), h.alias);
    assertFalse(/\d{3,4}-\d{4}/.test(body));
    const facts = JSON.parse(body).input.split("앞서 쓴 요약")[0];
    assertFalse(facts.includes(`${mask.label(hidden)}:`) || facts.includes("13시 52분"), "설정에 없는 가구");
  }
});

Deno.test("설정에 없는 가구는 요약 옆에 수와 할 일을 적는다", async () => {
  const data = pick("quiet", "emergency");
  const { ai } = fakeAi([{ text: "요약 대상 가구 1곳 가운데 지금 확인이 필요한 집은 없습니다.", facts: [4] }]);
  const { result } = await createBriefing("daily", data, { ai, allowedHouseholds: new Set([idOf("quiet")]), now: NOW });
  assertEquals(result.fallback, null);
  assertEquals(
    result.notice,
    "이 요약에는 가구 1곳이 들어 있지 않습니다. 그 가운데 할 일이 남은 집은 1곳입니다. 아래 사실 문장에서 확인해 주세요.",
  );
});

Deno.test("키나 설정이 없으면 AI를 부르지 않고 서버 문장을 준다", async () => {
  const data = DATA();
  assertEquals(geminiAi(settings("")), null);
  assertEquals((await createBriefing("daily", data, options(null, data))).result.fallback, "no_key");
  const { ai, inputs } = fakeAi([GOOD]);
  const { result } = await createBriefing("daily", data, { ai, allowedHouseholds: new Set(), now: NOW });
  assertEquals([result.fallback, inputs.length, result.facts.length > 0], ["no_allowed_households", 0, true]);
});

// ---------- Gemini 연결 ----------

const reply = (text: string, status = "completed") => ({
  status,
  steps: [{ type: "thought" }, { type: "model_output", content: [{ type: "text", text }] }],
  usage: { total_input_tokens: 7, total_output_tokens: 3, total_thought_tokens: 1 },
});
const ask = (respond: () => Response | Promise<Response>, onRequest?: (url: string, init: RequestInit) => void) =>
  geminiAi(settings(), (url, init) => {
    onRequest?.(String(url), init!);
    return Promise.resolve().then(respond);
  })!;

Deno.test("Interactions API의 요청과 응답 모양", async () => {
  let seen: { url: string; init: RequestInit } | undefined;
  const ai = ask(() => Response.json(reply("{}")), (url, init) => seen = { url, init });
  const schema = { type: "object" };
  const result = await ai({ system: "규칙", input: "사실", schema, maxOutputTokens: 100, signal: new AbortController().signal });
  assertEquals(result, { text: "{}", usage: { input: 7, output: 3, thought: 1 } });
  assertEquals(seen!.url, "https://generativelanguage.googleapis.com/v1beta/interactions");
  assertEquals(new Headers(seen!.init.headers).get("x-goog-api-key"), KEY);
  assertFalse(String(seen!.init.body).includes(KEY));
  assertEquals(JSON.parse(String(seen!.init.body)), {
    model: DEFAULT_MODEL,
    store: false,
    system_instruction: "규칙",
    input: "사실",
    response_format: { type: "text", mime_type: "application/json", schema },
    generation_config: { thinking_level: "minimal", max_output_tokens: 100 },
  });
});

Deno.test("설정값: 모델을 바꿀 수 있고 가구 목록을 쉼표로 나눈다", () => {
  const read = readSettings((name) => ({ GEMINI_MODEL: "other-model", AI_HOUSEHOLD_IDS: " a ,b,, " } as Record<string, string>)[name]);
  assertEquals(read, { apiKey: undefined, model: "other-model", allowedHouseholds: new Set(["a", "b"]) });
  assertEquals(settings().model, "gemini-3.5-flash-lite");
});

Deno.test("AI가 멈추면 까닭을 남기고 서버 문장을 준다. 오류 글과 키는 나오지 않는다", async (t) => {
  const leak = `주소 ?key=${KEY}`;
  const cases: [string, string, () => Response | Promise<Response>][] = [
    ["402", "http_402", () => new Response(leak, { status: 402 })],
    ["429", "http_429", () => new Response(leak, { status: 429 })],
    ["500", "http_500", () => new Response(leak, { status: 500 })],
    ["503", "http_503", () => new Response(leak, { status: 503 })],
    ["네트워크 오류", "network", () => Promise.reject(new TypeError(leak))],
    ["JSON이 아닌 응답", "bad_response", () => new Response("<html>")],
    ["빈 응답", "bad_response", () => Response.json(null)],
    ["잘린 응답", "bad_response", () => Response.json(reply('{"sentences":[', "incomplete"))],
    ["깨진 요약", "bad_response", () => Response.json(reply('{"sentences":['))],
    ["모양이 다른 요약", "bad_response", () => Response.json(reply('{"sentences":[{"text":1}]}'))],
  ];
  for (const [name, reason, respond] of cases) {
    await t.step(name, async () => {
      const logs: unknown[] = [];
      const original = console.error;
      console.error = (...args) => logs.push(...args);
      try {
        const { result } = await createBriefing("daily", DATA(), options(ask(respond), DATA()));
        assertEquals([result.summary, result.fallback], [null, reason as never]);
        assertEquals(result.facts.length, daily.facts.length);
        assertFalse(JSON.stringify([result, logs]).includes(KEY));
      } finally {
        console.error = original;
      }
    });
  }
});

Deno.test("늦으면 다시 쓰게 하는 것까지 합쳐 한도에서 끝난다", async (t) => {
  const wait = (ms: number, signal: AbortSignal) =>
    new Promise<void>((resolve, reject) => {
      const timer = setTimeout(resolve, ms);
      signal.addEventListener("abort", () => (clearTimeout(timer), reject(new AiError("timeout"))));
    });
  await t.step("첫 요청이 늦음 (기본 한도, 5초 안)", async () => {
    const started = performance.now();
    const ai = geminiAi(settings(), (_, init) => wait(60_000, init!.signal!).then(() => new Response()));
    const { result } = await createBriefing("daily", DATA(), options(ai, DATA()));
    assertEquals([result.summary, result.fallback], [null, "timeout"]);
    assert(performance.now() - started < 5000);
  });
  await t.step("두 번째 요청이 늦음", async () => {
    let calls = 0;
    const ai: Ai = async ({ signal }) => {
      calls += 1;
      await wait(60, signal);
      return { text: JSON.stringify({ sentences: [{ text: "가구 Z입니다.", facts: [1] }] }), usage: USAGE };
    };
    const { result } = await createBriefing("daily", DATA(), { ...options(ai, DATA()), budgetMs: 100 });
    assertEquals([calls, result.fallback], [2, "timeout"]);
  });
  await t.step("중단 신호를 무시하는 AI", async () => {
    const { result } = await createBriefing("daily", DATA(), { ...options(() => new Promise(() => {}), DATA()), budgetMs: 50 });
    assertEquals(result.fallback, "timeout");
  });
});

Deno.test("가구가 26곳을 넘어도 요약과 되돌리기가 맞다", async () => {
  const data = dataOf([...manyHomes(30), HOMES.noResponse]);
  const s = setup("daily", data);
  const { ai } = fakeAi([{ text: "가구 AE는 무응답 알림이 기관 단계입니다.", facts: s.cite("가구 AE:") }]);
  const { result } = await createBriefing("daily", data, options(ai, data));
  assertEquals(result.summary?.[0].text, "상계 1호는 무응답 알림이 기관 단계입니다.");
});

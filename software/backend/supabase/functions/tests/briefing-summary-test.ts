// AI 브리핑의 Gemini 연결, 요약 검사, 대체 동작 단위 시험. 가짜 AI만 쓴다 (네트워크, 키 없이 돈다).
// 실행 (저장소 루트): deno test software/backend/supabase/functions/tests/briefing-summary-test.ts
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { type Ai, AiError, DEFAULT_MODEL, geminiAi, readSettings } from "../_shared/briefing/ai.ts";
import { createBriefing } from "../_shared/briefing/briefing.ts";
import { checkSummary, type ProblemCode, type SummarySentence, todoList } from "../_shared/briefing/check.ts";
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
  const all = briefingFacts(kind, { ...data, households: mask.households(data.households) }, NOW, idsOf(data));
  const facts = all.filter((f) => f.sendable);
  const cite = (...parts: string[]) =>
    parts.map((part) => {
      const fact = facts.find((f) => f.text.includes(part));
      if (!fact) throw new Error(`없는 문장: ${part}`);
      return fact.id;
    });
  const codes = (...sentences: SummarySentence[]): ProblemCode[] => [
    ...new Set(checkSummary(sentences, facts, mask.label).map((p) => p.code)),
  ];
  return { all, facts, cite, codes };
}

// 가구 A = 상계 1호(무응답, 기관 단계), 가구 B = 하계 3호(방문 결과 없음), 가구 C = 하계 8호(할 일 없음, 보내지 않는다)
const DATA = () => pick("noResponse", "visitPending", "handled");
const daily = setup("daily", DATA());
const GOOD: SummarySentence[] = [
  { text: "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: daily.cite("가구 A: 12월 28일") },
  { text: "가구 B는 방문을 요청했으나 방문 결과가 아직 없습니다.", facts: daily.cite("가구 B: 12월 26일") },
];

Deno.test("맞는 요약은 통과한다", () => {
  assertEquals(daily.codes(...GOOD), []);
  const s = setup("daily", pick("offline", "twoAlerts", "test"));
  // 순서: 가구 B = 공릉 10호(비상, 무응답), 가구 C = 월계 5호(시험), 가구 A = 공릉 4호(끊김)
  assertEquals(
    s.codes(
      { text: "가구 B는 12월 28일 13시에 생긴 비상 알림과 5시 40분에 생긴 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: s.cite("가구 B: 12월 28일 13시", "가구 B: 12월 28일 5시") },
      { text: "가구 C는 시험 비상 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: s.cite("시험 비상 알림") },
      { text: "가구 A는 연결 끊김 알림이 기관 단계이고 아직 아무도 확인하지 않았으며, 마지막 수신은 12월 28일 7시 50분이고 6시간 40분 지났습니다.", facts: s.cite("연결 끊김 알림", "끊겨 있습니다") },
    ),
    [],
  );
});

Deno.test("틀린 요약을 잡는다", async (t) => {
  const A = daily.cite("가구 A: 12월 28일");
  const B = daily.cite("가구 B: 12월 26일");
  const [a, b] = GOOD;
  const cases: [string, ProblemCode, SummarySentence[]][] = [
    ["숫자 바뀜", "number", [{ text: "가구 A는 5시 50분에 생긴 무응답 알림이 기관 단계입니다.", facts: A }, b]],
    ["우리말 숫자 바뀜", "number", [{ text: "가구 A는 무응답 알림이 세 건입니다.", facts: A }, b]],
    ["다른 집의 숫자를 가져옴", "number", [{ text: "가구 A는 12월 26일에 생긴 무응답 알림이 기관 단계입니다.", facts: [...A, ...B] }, b]],
    ["없는 가구", "household", [a, { text: "가구 D는 무응답 알림이 있습니다.", facts: A }]],
    ["근거에 없는 가구", "household", [a, { ...b, facts: A }]],
    ["이름을 줄여 씀", "household", [{ text: "가구 A와 B는 무응답 알림입니다.", facts: [...A, ...B] }, b]],
    ["할 일 남은 집 빠짐", "missing_household", [{ text: "가구 A는 무응답 알림이 기관 단계입니다.", facts: A }]],
    ["기관 단계 빠짐", "missing_word", [{ text: "가구 A는 무응답 알림을 아직 아무도 확인하지 않았습니다.", facts: A }, b]],
    ["방문 결과 빠짐", "missing_word", [a, { text: "가구 B는 무응답 알림이 외출로 종료되었습니다.", facts: B }]],
    ["뜻 뒤집힘: 방문 결과 있음", "meaning", [a, { text: "가구 B는 방문 결과가 있습니다.", facts: B }]],
    ["뜻 뒤집힘: 방문을 마침", "meaning", [a, { text: "가구 B는 방문을 마쳤습니다.", facts: B }]],
    ["뜻 뒤집힘: 확인함", "meaning", [{ text: "가구 A는 기관 단계 무응답 알림을 보호자가 확인했습니다.", facts: A }, b]],
    ["뜻 뒤집힘: 종료됨", "meaning", [{ text: "가구 A는 기관 단계 무응답 알림이 종료되었습니다.", facts: A }, b]],
    ["다른 집에 기관 단계", "meaning", [a, { text: "가구 B는 기관 단계이며 방문 결과가 없습니다.", facts: B }]],
    ["종료 사유 바뀜", "meaning", [a, { text: "가구 B의 알림은 병원으로 종료되었습니다.", facts: B }]],
    ["건강 추측", "banned_word", [{ text: "가구 A는 건강이 나빠졌을 수 있습니다.", facts: A }, b]],
    ["원인 추측", "banned_word", [a, { text: "가구 B는 외출 때문에 무응답이었습니다.", facts: B }]],
    ["추측하는 말끝", "banned_word", [{ text: "가구 A는 무응답인 것 같습니다.", facts: A }, b]],
    ["없는 근거 번호", "evidence", [{ text: "가구 A는 무응답 알림입니다.", facts: [...A, 99] }, b]],
    ["근거 번호 없음", "evidence", [a, { text: "확인했습니다.", facts: [] }]],
    ["없는 비상을 덧붙임", "meaning", [a, { text: "가구 B는 비상 알림이 있고 방문 결과가 아직 없습니다.", facts: B }]],
    ["보내지 않은 움직임을 말함", "meaning", [{ text: "가구 A는 움직임이 줄었습니다.", facts: A }, b]],
    ["너무 긴 글", "shape", [{ text: `가구 A는 ${"보호자가".repeat(2000)}`, facts: A }]],
    ["한 칸에 두 문장", "shape", [{ text: "가구 A는 무응답 알림이 기관 단계입니다. 아직 아무도 확인하지 않았습니다.", facts: A }, b]],
    ["같은 집을 두 번", "shape", [a, a]],
    ["집보다 많은 문장", "shape", [a, b, a]],
    ["한 문장에 두 집", "whole_group", [{ text: "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았으며, 가구 B는 방문 결과가 없습니다.", facts: [...A, ...B] }, b]],
  ];
  for (const [name, code, sentences] of cases) {
    await t.step(name, () => assert(daily.codes(...sentences).includes(code), JSON.stringify(daily.codes(...sentences))));
  }
});

Deno.test("맞는 낱말 뒤에 붙은 부정과 되돌림을 잡는다", async (t) => {
  const s = setup("daily", pick("emergency", "offline"));
  // 가구 A = 중계 2호(비상), 가구 B = 공릉 4호(끊김)
  const facts = s.facts.map((f) => f.id);
  const rest = "가구 B는 연결 끊김 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.";
  assertEquals(s.codes({ text: "가구 A는 비상 알림이 기관 단계이고 담당자가 확인했습니다.", facts }, { text: rest, facts }), []);
  for (const text of [
    "가구 A는 기관 단계 알림이 있으나 비상은 없었습니다.",
    "가구 A는 비상 알림이 기관 단계이나 확인이 필요하지 않습니다.",
    "가구 A는 비상 알림이 기관 단계에서 해제되었습니다.",
    "가구 A는 비상 알림이 기관 단계가 아닙니다.",
    "가구 A는 비상 알림이 기관 단계이고 정상입니다.",
    "가구 A는 비상 알림이 기관 단계이고 연결이 끊긴 것은 아닙니다.",
  ]) await t.step(text, () => assert(s.codes({ text, facts }, { text: rest, facts }).includes("meaning")));

  // "정상"으로 닫힌 알림은 지금 정상이라는 말을 뒷받침하지 않는다.
  const data = pick("visitPending");
  data.alerts[0].close_reason = "normal";
  const closed = setup("daily", data);
  const ids = closed.facts.map((f) => f.id);
  assertEquals(closed.codes({ text: "가구 A는 무응답 알림이 정상으로 종료되었고 방문 결과는 아직 없습니다.", facts: ids }), []);
  assertEquals(closed.codes({ text: "가구 A는 정상이고 방문 결과는 아직 없습니다.", facts: ids }), ["meaning"]);
});

Deno.test("여러 집을 세거나 묶는 말과 읽을 수 없는 숫자를 잡는다", async (t) => {
  const facts = daily.facts.map((f) => f.id);
  for (const text of [
    "지금 확인이 필요한 집은 1곳입니다.",
    "지금 확인이 필요한 집은 없습니다.",
    "지금 연결이 끊긴 집은 없습니다.",
    "최근 7일 알림은 4건입니다.",
    "나머지 가구는 모두 정상입니다.",
    "맡은 가구 8곳 모두 지금 확인이 필요합니다.",
    "지금 확인이 필요한 집은 가구 A입니다.",
    "가구 A만 기관 단계입니다.",
    "가구 A와 가구 B는 모두 무응답 알림입니다.",
    "확인이 필요한 집은 스무 곳입니다.",
  ]) await t.step(text, () => assert(daily.codes(GOOD[1], { text, facts }).includes("whole_group"), text));
  for (const words of ["알림이 열두 건", "알림이 십 건", "알림이 사흘째", "알림이 어제 오후 5시 40분에 생겨"]) {
    await t.step(words, () => assert(daily.codes(GOOD[1], { text: `가구 A는 무응답 ${words} 기관 단계입니다.`, facts }).includes("number")));
  }
});

Deno.test("열린 비상이 있는 집에는 비상이라는 말이 있어야 한다", () => {
  const s = setup("daily", pick("twoAlerts"));
  assertEquals(todoList(s.facts, () => "가구 A"), ["가구 A (비상, 무응답, 기관 단계, 아직 아무도 확인하지 않음)"]);
  const text = "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.";
  assertEquals(s.codes({ text, facts: s.cite("무응답") }), ["missing_word"]);
});

Deno.test("시험 알림뿐인 집에는 시험이라는 말이 있어야 한다", () => {
  const s = setup("daily", pick("test"));
  assertEquals(s.codes({ text: "가구 A는 비상 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: s.cite("시험 비상 알림") }), ["meaning", "missing_word"]);
  // 진짜 알림이 함께 있어도 시험이라는 말과 진짜 알림의 종류가 빠지지 않는다.
  const both = setup("daily", pick("testAndReal"));
  const facts = both.facts.map((f) => f.id);
  assertEquals(todoList(both.facts, () => "가구 A"), ["가구 A (무응답, 시험 알림, 기관 단계, 아직 아무도 확인하지 않음)"]);
  const rest = "무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.";
  assertEquals(both.codes({ text: `가구 A는 시험 비상 알림과 ${rest}`, facts }), []);
  assertEquals(both.codes({ text: `가구 A는 비상 알림과 ${rest}`, facts }), ["meaning", "missing_word"]);
});

Deno.test("종료 사유를 지금 상태처럼 쓰면 막는다", () => {
  for (const [reason, good, bad] of [["outing", "외출로", "지금 외출 중이고"], ["hospital", "병원으로", "병원에 있고"], ["outing", "외출로", "외출 중이며 무응답 알림이 종료되었고"]] as const) {
    const data = pick("visitPending");
    data.alerts[0].close_reason = reason;
    const s = setup("daily", data);
    const facts = s.facts.map((f) => f.id);
    assertEquals(s.codes({ text: `가구 A는 무응답 알림이 ${good} 종료되었고 방문 결과는 아직 없습니다.`, facts }), []);
    assertEquals(s.codes({ text: `가구 A는 ${bad} 방문 결과는 아직 없습니다.`, facts }), ["meaning"]);
  }
});

Deno.test("아무도 확인하지 않은 알림은 그 말이 있어야 한다", () => {
  const s = setup("daily", pick("twoAlerts"));
  const facts = s.facts.map((f) => f.id);
  assertEquals(s.codes({ text: "가구 A는 비상 알림이 기관 단계입니다.", facts }), ["missing_word"]);
  assertEquals(s.codes({ text: "가구 A는 비상 알림이 기관 단계이고 아직 확인하지 않았습니다.", facts }), ["missing_word"]);
  assertEquals(s.codes({ text: "가구 A는 비상 알림과 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts }), []);
});

// ---------- 요약의 흐름 ----------

const options = (ai: Ai | null, data: BriefingData) => ({ ai, allowedHouseholds: idsOf(data), now: NOW });

Deno.test("통과한 요약은 별칭으로 되돌리고 사실 문장과 함께 준다", async () => {
  const { ai, inputs } = fakeAi(GOOD);
  const { result, trace } = await createBriefing("daily", DATA(), options(ai, DATA()));
  assertEquals(inputs.length, 1);
  assertEquals(result.fallback, null);
  assertEquals(result.notice, null);
  // 앞의 두 문장은 서버가 센 것이고, 그 뒤가 AI 문장이다.
  assertEquals(result.summary!.slice(0, 2).map((x) => x.text), daily.all.filter((f) => f.headline).map((f) => f.text));
  assertStringIncludes(result.summary![2].text, "상계 1호는 무응답 알림이 기관 단계이고");
  assertEquals(result.facts.length, daily.all.length);
  assert(result.facts.some((f) => f.text.startsWith("상계 1호:")));
  assertEquals(trace.usage, USAGE);
});

Deno.test("AI가 어떤 순서로 쓰든 사실 문장의 순서대로 놓고, 진짜 비상이 열린 집을 맨 앞에 둔다", async () => {
  // 시험 비상도 status_rank가 1이고 먼저 받았지만, 진짜 비상이 앞이다.
  const data = pick("test", "visitPending", "noResponse", "emergency", "offline");
  const s = setup("daily", data);
  const sentence = (label: string, text: string) => ({ text: `${label}는 ${text}`, facts: s.facts.filter((f) => f.text.startsWith(`${label}:`)).map((f) => f.id) });
  const unacked = "기관 단계이고 아직 아무도 확인하지 않았습니다.";
  const { ai, inputs } = fakeAi([
    sentence("가구 B", "방문을 요청했고 방문 결과는 아직 없습니다."),
    sentence("가구 C", `무응답 알림이 ${unacked}`),
    sentence("가구 A", `시험 비상 알림이 ${unacked}`),
    sentence("가구 E", `연결 끊김 알림이 ${unacked}`),
    sentence("가구 D", "비상 알림이 기관 단계이고 담당자가 확인했습니다."),
  ]);
  const { result } = await createBriefing("daily", data, options(ai, data));
  assertEquals([result.fallback, inputs.length], [null, 1]);
  const homes = result.summary!.filter((x) => /^.. \d+호는/.test(x.text)).map((x) => x.text.split("는 ")[0]);
  assertEquals(homes, ["중계 2호", "월계 5호", "상계 1호", "공릉 4호", "하계 3호"]);
});

Deno.test("할 일이 남은 집이 다섯 곳을 넘으면 앞의 다섯 곳만 보내고 나머지는 이름을 적는다", async () => {
  const data = pick("visitPending", "noResponse", "emergency", "offline", "twoAlerts", "testAndReal");
  const s = setup("daily", data);
  assertEquals(new Set(s.facts.map((f) => f.householdId)).size, 5);
  assertFalse(s.facts.some((f) => f.householdId === idOf("visitPending")));
  const list = ["가구 E", "가구 C", "가구 F", "가구 B", "가구 D"].map((label) => {
    const facts = s.facts.filter((f) => f.text.startsWith(`${label}:`));
    const [item] = todoList(facts, () => label);
    const kinds = { "가구 E": "비상 알림과 무응답 알림이", "가구 C": "비상 알림이", "가구 F": "시험 비상 알림과 무응답 알림이", "가구 B": "무응답 알림이", "가구 D": "연결 끊김 알림이" }[label];
    const end = item.includes("아무도") ? "아직 아무도 확인하지 않았습니다." : "담당자가 확인했습니다.";
    return { text: `${label}는 ${kinds} 기관 단계이고 ${end}`, facts: facts.map((f) => f.id) };
  });
  const { result } = await createBriefing("daily", data, options(fakeAi(list).ai, data));
  assertEquals(result.fallback, null);
  assertEquals(result.notice, "위 요약에 상황을 적지 않은 집: 하계 3호 (방문 결과는 아직 없음). 아래 사실 문장에서 확인해 주세요.");
});

Deno.test("어긋나면 틀린 곳을 알려 한 번만 다시 쓰게 하고, 또 어긋나면 서버 문장만 준다", async () => {
  const bad = [{ text: "가구 A는 무응답 알림이 기관 단계입니다.", facts: daily.cite("가구 A: 12월 28일") }];
  const fixed = fakeAi(bad, GOOD);
  const good = await createBriefing("daily", DATA(), options(fixed.ai, DATA()));
  assertEquals([good.result.fallback, fixed.inputs.length], [null, 2]);
  assertStringIncludes(fixed.inputs[1], "가구 B: 할 일이 남은 집인데 빠졌습니다.");

  const stubborn = fakeAi(bad);
  const { result } = await createBriefing("daily", DATA(), options(stubborn.ai, DATA()));
  assertEquals([result.summary, result.fallback, stubborn.inputs.length], [null, "check_failed", 2]);
  assertEquals(result.facts.length, daily.all.length);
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

Deno.test("설정에 없는 집의 비상도 요약의 센 문장과 안내에 나온다", async () => {
  const data = pick("noResponse", "emergency");
  const s = setup("daily", data);
  const { ai, inputs } = fakeAi([{ text: "가구 A는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: s.cite("가구 A:") }]);
  const { result } = await createBriefing("daily", data, { ai, allowedHouseholds: new Set([idOf("noResponse")]), now: NOW });
  assertEquals(result.fallback, null);
  assertStringIncludes(result.summary![0].text, "맡은 가구 2곳 가운데 지금 확인이 필요한 집은 2곳입니다.");
  assertStringIncludes(result.summary![1].text, "알림은 2건입니다 (무응답 1건, 비상 1건).");
  assertEquals(result.notice, "위 요약에 상황을 적지 않은 집: 중계 2호 (비상, 기관 단계). 아래 사실 문장에서 확인해 주세요.");
  assertFalse(/비상|곳/.test(inputs[0].split("사실:")[1]));
});

Deno.test("보낼 집에 할 일이 없으면 AI를 부르지 않고 서버 문장으로 요약한다", async () => {
  const data = pick("quiet", "emergency");
  const { ai, inputs } = fakeAi(GOOD);
  const { result } = await createBriefing("daily", data, { ai, allowedHouseholds: new Set([idOf("quiet")]), now: NOW });
  assertEquals([inputs.length, result.fallback, result.summary?.length], [0, null, 2]);
  assertStringIncludes(result.notice!, "중계 2호 (비상, 기관 단계)");
});

Deno.test("키나 설정이 없으면 AI를 부르지 않고 서버 문장을 준다", async () => {
  const data = DATA();
  assertEquals(geminiAi(settings("")), null);
  assertEquals((await createBriefing("daily", data, options(null, data))).result.fallback, "no_key");
  const { ai, inputs } = fakeAi(GOOD);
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
        assertEquals(result.facts.length, daily.all.length);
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
  const { ai } = fakeAi([{ text: "가구 AE는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", facts: s.cite("가구 AE:") }]);
  const { result } = await createBriefing("daily", data, options(ai, data));
  assertEquals(result.summary?.at(-1)?.text, "상계 1호는 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.");
});
